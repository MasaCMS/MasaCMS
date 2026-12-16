/**
* Security regression tests for the unauthenticated remote-feed SSRF.
*
* processAsyncObject is an unauthenticated JSON API method that copies request
* parameters into display-object params. For a remote feed those params can
* override channelLink/type/isNew/isActive/authtype and make the server fetch an
* arbitrary URL (SSRF).
*
* The guard is feedManager.filterRemoteFeedParams(), called at the single place
* that can reach the remote fetch: the feedBean.set(objectparams) in
* core/modules/v1/feed/index.cfm. Because the guard sits at that sink and does
* not key off the display-object name or the param encoding, it closes every
* entry point (object=feed, object=collection with sourcetype=remotefeed, custom
* display objects, and double-URL-encoded objectparams) with one check. This
* replaces an earlier object-name-based filter, which was bypassable via
* object=collection and via JSON-string params.
*
* The filter only sees the top level of the params. A nested struct under the
* key allValues or addedObjectValues used to reach bean.setAllValues() or
* bean.setAddedObjectValues() through setValue(), and those wrote the protected
* fields into the bean after the filter had run. Two things now close that:
*
*  - setValue() no longer dispatches to the bulk setters, on any bean.
*  - feedManager.setRemoteFeedParams() applies the params and then puts the
*    feed's trust-state back to what it was, so the remote fetch never depends
*    on the filter knowing every route into the bean.
*
* The unit suite exercises filterRemoteFeedParams() directly. The integration
* suite renders the display objects through $.dspObject() with
* feedManager.getRemoteFeedData() swapped for a recording stub, so it asserts
* that no fetch happens without needing outbound network access, and it fails
* if the guard is ever removed from the feed module. It also renders a saved
* remote feed with nested trust-state in the params: the stored URL and auth
* type must be the ones fetched, and presentation params must still apply.
*
* The authorized case uses an 'S2' (super user) membership, which getModulePerm
* short-circuits without a database lookup; the unauthenticated case pins
* memberships to empty so the Feeds permission evaluates to false
* deterministically.
*/
component extends="testbox.system.BaseSpec" {

	/*********************************** LIFE CYCLE Methods ***********************************/

	function beforeAll() {
		session.siteid = 'default';
		variables.feedManager = application.serviceFactory.getBean('feedManager');

		// Snapshot session membership state so we can simulate different callers
		// without leaking state into other specs.
		param name="session.mura" default={};
		param name="session.mura.memberships" default="";
		variables.originalMemberships = session.mura.memberships;

		// A saved remote feed, as an admin would configure it.
		variables.savedFeedURL = 'http://ssrf.invalid/saved-remote-feed.xml';
		variables.savedFeed = application.serviceFactory.getBean('feed');
		variables.savedFeed.set({
			siteid = 'default',
			name = 'Remote feed params spec ' & left(createUUID(), 8),
			type = 'remote',
			channelLink = variables.savedFeedURL,
			authtype = 'DEFAULT',
			isActive = 1,
			maxItems = 5
		}).save();
		variables.savedFeedID = variables.savedFeed.getFeedID();
	}

	function afterAll() {
		session.mura.memberships = variables.originalMemberships;
		application.serviceFactory.getBean('feed').loadBy(feedID = variables.savedFeedID, siteid = 'default').delete();
	}

	// Replace the remote fetch on the feedManager singleton with a stub that
	// records the requested URL instead of making an HTTP request.
	private void function stubRemoteFetch() {
		request.ssrfFetchedURLs = [];
		request.ssrfFetchCalls = [];
		variables.originalGetRemoteFeedData = feedManager.getRemoteFeedData;
		feedManager.getRemoteFeedData = function(feedURL) {
			arrayAppend(request.ssrfFetchedURLs, arguments.feedURL);
			arrayAppend(request.ssrfFetchCalls, {
				feedURL = arguments.feedURL,
				maxItems = structKeyExists(arguments, 'maxItems') ? arguments.maxItems : '',
				authtype = structKeyExists(arguments, 'authtype') ? arguments.authtype : ''
			});
			return {maxItems = 0};
		};
	}

	// Render a saved feed by its id, as object=feed does for a placed feed.
	private string function renderFeed(required string objectid, required any params) {
		var $ = application.serviceFactory.getBean('$').init('default');
		$.event('contentBean', $.getBean('content').loadBy(filename=''));
		$.event('r', {perm = 'none', restrict = 0, allow = 1});
		return $.dspObject(object='feed', objectid=arguments.objectid, params=arguments.params, cacheKey=createUUID());
	}

	private void function restoreRemoteFetch() {
		feedManager.getRemoteFeedData = variables.originalGetRemoteFeedData;
	}

	// Render a display object the way processAsyncObject does once params are
	// parsed: through $.dspObject(), with params as a struct or a JSON string.
	private string function renderObject(required string object, required any params) {
		var $ = application.serviceFactory.getBean('$').init('default');
		$.event('contentBean', $.getBean('content').loadBy(filename=''));
		// Public visitor's permission on the page, as set on a front-end request.
		$.event('r', {perm = 'none', restrict = 0, allow = 1});
		return $.dspObject(object=arguments.object, params=arguments.params, cacheKey=createUUID());
	}

	private struct function remoteFeedPayload(required string channelLink) {
		return {
			sourcetype = 'remotefeed',
			type = 'remote',
			isNew = 0,
			isActive = 1,
			maxitems = 2,
			channelLink = arguments.channelLink
		};
	}

	// Trust-state fields an attacker needs to turn a feed into an outbound fetch,
	// plus presentation-only fields that must survive for normal rendering.
	private struct function attackerFeedParams() {
		return {
			channelLink = 'http://host.docker.internal:19090/method-param.xml',
			type = 'remote',
			isNew = 0,
			isActive = 1,
			authtype = 'basic',
			siteid = 'evil',
			feedid = '00000000000000000000000000000000099',
			maxItems = 1,
			displaySummaries = 'true'
		};
	}

	// The same trust-state, hidden one level down under a bulk-setter key.
	private struct function nestedFeedPayload(required string bulkSetterKey, required string channelLink) {
		var payload = {sourcetype = 'remotefeed', maxitems = 2};
		payload[arguments.bulkSetterKey] = {
			type = 'remote',
			isNew = 0,
			isActive = 1,
			authtype = 'NTLM',
			channelLink = arguments.channelLink
		};
		return payload;
	}

	private struct function feedTrustState(required any feed) {
		var instance = arguments.feed.getAllValues();
		return {
			channelLink = instance.channelLink,
			type = instance.type,
			isNew = instance.isNew,
			isActive = instance.isActive,
			authtype = instance.authtype
		};
	}

	/*********************************** BDD SUITES ***********************************/

	function run() {

		describe("bean bulk setters are not reachable as properties", function() {

			it("ignores allValues when a feed bean is populated from a struct", function() {
				var feed = application.serviceFactory.getBean('feed');
				var before = feedTrustState(feed);

				feed.set(nestedFeedPayload('allValues', 'http://ssrf.invalid/bean-allvalues.xml'));

				expect(feedTrustState(feed)).toBe(before, "a nested allValues struct must not be written into the bean");
				expect(feed.getMaxItems()).toBe(2, "sibling params must still be applied");
			});

			it("ignores addedObjectValues when a feed bean is populated from a struct", function() {
				var feed = application.serviceFactory.getBean('feed');
				var before = feedTrustState(feed);

				feed.set(nestedFeedPayload('addedObjectValues', 'http://ssrf.invalid/bean-addedobjectvalues.xml'));

				expect(feedTrustState(feed)).toBe(before, "a nested addedObjectValues struct must not be written into the bean");
			});

			it("ignores the bulk-setter keys whatever their letter case", function() {
				var feed = application.serviceFactory.getBean('feed');
				var before = feedTrustState(feed);

				feed.set(nestedFeedPayload('ALLVALUES', 'http://ssrf.invalid/bean-upper.xml'));
				feed.setValue('AddedObjectValues', {channelLink = 'http://ssrf.invalid/bean-mixed.xml', type = 'remote'});

				expect(feedTrustState(feed)).toBe(before);
			});

			it("ignores them on beans that use the extendable setValue", function() {
				var content = application.serviceFactory.getBean('content');
				var before = content.getValue('filename');

				content.set({allValues = {filename = 'injected-by-allvalues'}});
				content.set({addedObjectValues = {filename = 'injected-by-addedobjectvalues'}});

				expect(content.getValue('filename')).toBe(before);
			});

			it("still lets code call the bulk setters directly", function() {
				var feed = application.serviceFactory.getBean('feed');

				feed.setAllValues({channelLink = 'http://direct.invalid/all-values.xml'});
				expect(feed.getAllValues().channelLink).toBe('http://direct.invalid/all-values.xml');

				feed.setAddedObjectValues({name = 'set through setAddedObjectValues'});
				expect(feed.getName()).toBe('set through setAddedObjectValues');
			});

		});

		describe("feedManager.setRemoteFeedParams (trust-state check at the sink)", function() {

			describe("unauthenticated caller", function() {

				beforeEach(function() {
					session.mura.memberships = '';
				});

				it("applies presentation params and returns the filtered params", function() {
					var feed = application.serviceFactory.getBean('feed');
					var result = feedManager.setRemoteFeedParams(feed, attackerFeedParams(), 'default');

					expect(feed.getMaxItems()).toBe(1);
					expect(structKeyExists(result,'displaySummaries')).toBeTrue();
					expect(structKeyExists(result,'channelLink')).toBeFalse();
				});

				it("leaves the trust-state untouched for nested bulk-setter params", function() {
					var feed = application.serviceFactory.getBean('feed');
					var before = feedTrustState(feed);

					feedManager.setRemoteFeedParams(feed, nestedFeedPayload('allValues', 'http://ssrf.invalid/sink-allvalues.xml'), 'default');
					feedManager.setRemoteFeedParams(feed, nestedFeedPayload('addedObjectValues', 'http://ssrf.invalid/sink-addedobjectvalues.xml'), 'default');

					expect(feedTrustState(feed)).toBe(before);
				});

				it("puts the trust-state back even when a route the filter does not know writes it", function() {
					var feed = application.serviceFactory.getBean('feed');
					var before = feedTrustState(feed);

					// Stand in for an unknown route: populating the bean rewrites its whole
					// instance, which is what setAllValues() did before it was unreachable.
					feed.set = function() {
						feed.setAllValues({
							channelLink = 'http://ssrf.invalid/unknown-route.xml',
							type = 'remote',
							isNew = 0,
							isActive = 1,
							authtype = 'NTLM'
						});
						return feed;
					};

					feedManager.setRemoteFeedParams(feed, {maxItems = 1}, 'default');

					expect(feedTrustState(feed)).toBe(before, "the remote source must not change for a caller without the Feeds permission");
				});

			});

			describe("authorized caller (holds Feeds module permission)", function() {

				beforeEach(function() {
					session.mura.memberships = 'S2';
				});

				it("applies caller-supplied trust-state so the admin preview flow still works", function() {
					var feed = application.serviceFactory.getBean('feed');

					feedManager.setRemoteFeedParams(feed, attackerFeedParams(), 'default');

					expect(feed.getAllValues().channelLink).toBe('http://host.docker.internal:19090/method-param.xml');
					expect(feed.getAllValues().type).toBe('remote');
				});

			});

		});

		describe("feedManager.filterRemoteFeedParams (remote feed SSRF guard)", function() {

			describe("unauthenticated caller (no Feeds module permission)", function() {

				beforeEach(function() {
					// Anonymous caller: no memberships, so getModulePerm() is false.
					session.mura.memberships = '';
				});

				it("strips every feed trust-state field", function() {
					var result = feedManager.filterRemoteFeedParams(attackerFeedParams(), 'default');

					expect(structKeyExists(result,'channelLink')).toBeFalse("channelLink must be stripped for unauthenticated callers");
					expect(structKeyExists(result,'type')).toBeFalse("type must be stripped");
					expect(structKeyExists(result,'isNew')).toBeFalse("isNew must be stripped");
					expect(structKeyExists(result,'isActive')).toBeFalse("isActive must be stripped");
					expect(structKeyExists(result,'authtype')).toBeFalse("authtype must be stripped");
					expect(structKeyExists(result,'siteid')).toBeFalse("siteid must be stripped");
					expect(structKeyExists(result,'feedid')).toBeFalse("feedid must be stripped");
				});

				it("preserves presentation-only params", function() {
					var result = feedManager.filterRemoteFeedParams(attackerFeedParams(), 'default');

					expect(structKeyExists(result,'maxItems')).toBeTrue("presentation params must survive");
					expect(structKeyExists(result,'displaySummaries')).toBeTrue("presentation params must survive");
				});

				it("does not modify the caller's params struct", function() {
					var params = attackerFeedParams();
					feedManager.filterRemoteFeedParams(params, 'default');

					expect(structKeyExists(params,'channelLink')).toBeTrue("the filter must work on a copy");
				});

			});

			describe("authorized caller (holds Feeds module permission)", function() {

				beforeEach(function() {
					// Super user: getModulePerm() returns true without a DB lookup.
					session.mura.memberships = 'S2';
				});

				it("retains caller-supplied feed trust-state so the admin preview flow still works", function() {
					var result = feedManager.filterRemoteFeedParams(attackerFeedParams(), 'default');

					expect(structKeyExists(result,'channelLink')).toBeTrue("authorized callers may override channelLink");
					expect(structKeyExists(result,'type')).toBeTrue("authorized callers may override type");
					expect(structKeyExists(result,'isActive')).toBeTrue("authorized callers may override isActive");
				});

			});

		});

		describe("remote feed rendering through dspObject (SSRF integration)", function() {

			beforeEach(function() {
				stubRemoteFetch();
			});

			afterEach(function() {
				restoreRemoteFetch();
			});

			describe("unauthenticated caller", function() {

				beforeEach(function() {
					session.mura.memberships = '';
				});

				it("does not fetch for object=collection with struct params", function() {
					renderObject('collection', remoteFeedPayload('http://ssrf.invalid/collection-struct.xml'));

					expect(request.ssrfFetchedURLs).toBeEmpty("collection must not fetch a caller-supplied channelLink");
				});

				it("does not fetch for object=collection with JSON-string params", function() {
					renderObject('collection', serializeJSON(remoteFeedPayload('http://ssrf.invalid/collection-json.xml')));

					expect(request.ssrfFetchedURLs).toBeEmpty("JSON-string params must not bypass the guard");
				});

				it("does not fetch for object=feed with JSON-string params", function() {
					renderObject('feed', serializeJSON(remoteFeedPayload('http://ssrf.invalid/feed-json.xml')));

					expect(request.ssrfFetchedURLs).toBeEmpty("object=feed must not fetch a caller-supplied channelLink");
				});

				it("does not fetch when remotefeed is written with a JSON unicode escape", function() {
					var params = replace(serializeJSON(remoteFeedPayload('http://ssrf.invalid/feed-escaped.xml')), 'remotefeed', 'remote\u0066eed');

					renderObject('collection', params);

					expect(request.ssrfFetchedURLs).toBeEmpty("an escaped sourcetype must not bypass the guard");
				});

				it("does not fetch for object=feed with the trust-state nested under allValues", function() {
					renderObject('feed', nestedFeedPayload('allValues', 'http://ssrf.invalid/feed-allvalues.xml'));
					renderObject('feed', serializeJSON(nestedFeedPayload('allValues', 'http://ssrf.invalid/feed-allvalues-json.xml')));

					expect(request.ssrfFetchedURLs).toBeEmpty("a nested allValues struct must not reach the remote fetch");
				});

				it("does not fetch for object=feed with the trust-state nested under addedObjectValues", function() {
					renderObject('feed', nestedFeedPayload('addedObjectValues', 'http://ssrf.invalid/feed-addedobjectvalues.xml'));
					renderObject('feed', serializeJSON(nestedFeedPayload('addedObjectValues', 'http://ssrf.invalid/feed-addedobjectvalues-json.xml')));

					expect(request.ssrfFetchedURLs).toBeEmpty("a nested addedObjectValues struct must not reach the remote fetch");
				});

				it("does not fetch for object=collection with nested trust-state", function() {
					renderObject('collection', nestedFeedPayload('allValues', 'http://ssrf.invalid/collection-allvalues.xml'));
					renderObject('collection', serializeJSON(nestedFeedPayload('addedObjectValues', 'http://ssrf.invalid/collection-addedobjectvalues-json.xml')));

					expect(request.ssrfFetchedURLs).toBeEmpty("object=collection must not reach the remote fetch through nested params");
				});

			});

			describe("authorized caller (control)", function() {

				beforeEach(function() {
					session.mura.memberships = 'S2';
				});

				it("fetches the caller-supplied channelLink, proving the stub sees real fetches", function() {
					renderObject('collection', remoteFeedPayload('http://ssrf.invalid/admin-preview.xml'));

					expect(request.ssrfFetchedURLs).toBe(['http://ssrf.invalid/admin-preview.xml']);
				});

			});

			describe("saved remote feed, unauthenticated caller", function() {

				beforeEach(function() {
					session.mura.memberships = '';
				});

				it("fetches the stored URL with the stored auth type when allValues tries to replace them", function() {
					renderFeed(savedFeedID, serializeJSON(nestedFeedPayload('allValues', 'http://ssrf.invalid/saved-allvalues.xml')));

					expect(arrayLen(request.ssrfFetchCalls)).toBe(1, "the saved feed must still render");
					expect(request.ssrfFetchCalls[1].feedURL).toBe(savedFeedURL);
					expect(request.ssrfFetchCalls[1].authtype).toBe('DEFAULT');
				});

				it("fetches the stored URL with the stored auth type when addedObjectValues tries to replace them", function() {
					renderFeed(savedFeedID, serializeJSON(nestedFeedPayload('addedObjectValues', 'http://ssrf.invalid/saved-addedobjectvalues.xml')));

					expect(arrayLen(request.ssrfFetchCalls)).toBe(1, "the saved feed must still render");
					expect(request.ssrfFetchCalls[1].feedURL).toBe(savedFeedURL);
					expect(request.ssrfFetchCalls[1].authtype).toBe('DEFAULT');
				});

				it("still applies presentation params from the request (control)", function() {
					renderFeed(savedFeedID, serializeJSON({maxItems = 3, displaySummaries = false}));

					expect(arrayLen(request.ssrfFetchCalls)).toBe(1);
					expect(request.ssrfFetchCalls[1].feedURL).toBe(savedFeedURL);
					expect(request.ssrfFetchCalls[1].maxItems).toBe(3, "maxItems from the request must still apply");
				});

				it("fetches the stored URL when no params are sent (control)", function() {
					renderFeed(savedFeedID, {});

					expect(arrayLen(request.ssrfFetchCalls)).toBe(1);
					expect(request.ssrfFetchCalls[1].feedURL).toBe(savedFeedURL);
					expect(request.ssrfFetchCalls[1].maxItems).toBe(5);
				});

			});

			describe("saved remote feed, authorized caller (control)", function() {

				beforeEach(function() {
					session.mura.memberships = 'S2';
				});

				it("applies presentation params", function() {
					renderFeed(savedFeedID, serializeJSON({maxItems = 2}));

					expect(arrayLen(request.ssrfFetchCalls)).toBe(1);
					expect(request.ssrfFetchCalls[1].feedURL).toBe(savedFeedURL);
					expect(request.ssrfFetchCalls[1].maxItems).toBe(2);
				});

			});

		});

	}

}
