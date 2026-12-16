/**
* Security tests for the Favorites display object's AJAX templates
* (core/modules/v1/favorites/ajax/).
*
* A favorite always belongs to the visitor who makes the request: its owner is
* the session's personalization ID, never a user ID sent in the URL, and only
* that visitor can delete it. saveFavorite.cfm answers with JSON whose link text
* is the page's menu title, encoded, so nothing from the request is written into
* the response as markup.
*
* The templates are requested over HTTP from the running app, the way the
* front-end script calls them, with separate cookie jars: an anonymous visitor
* and two site members. The site's personalization is "user", so an anonymous
* visitor has no personalization ID. A request turned away by the new checks
* gets a 403 and changes nothing in tusersfavorites; that is asserted
* explicitly, so a request that fails for an unrelated reason doesn't count as
* blocked.
*/
component extends="testbox.system.BaseSpec"{

	/*********************************** LIFE CYCLE Methods ***********************************/

	function beforeAll(){
		session.siteid = 'default';
		variables.$ = application.serviceFactory.getBean('$').init('default');
		variables.favoriteManager = application.favoriteManager;

		var root = "http://localhost:" & getPageContext().getRequest().getLocalPort() & application.configBean.getContext();
		variables.apiURL = root & "/index.cfm/_api/json/v1/default/";
		variables.favoritesURL = root & "/core/modules/v1/favorites/ajax/";
		variables.suffix = lCase(left(replace(createUUID(), '-', '', 'all'), 10));
		variables.anonUserID = 'favspec-anon-' & suffix;

		// Markup sent as favoriteName; it must never come back in the response.
		variables.markup = [
			'<b>marker-' & suffix & '</b>',
			'<i data-x=1>marker-' & suffix & '</i>'
		];

		variables.page = $.getBean('content').set({
			siteid='default',
			parentid='00000000000000000000000000000000001',
			type='Page',
			title='Favorites spec <b>' & suffix & '</b>',
			menutitle='Favorites spec <b>' & suffix & '</b>',
			approved=1,
			display=1
		}).save();

		variables.password = 'Fav-Spec-' & suffix & '!';
		variables.memberA = makeMember('a');
		variables.memberB = makeMember('b');
	}

	function afterAll(){
		for(var userID in [memberA.getUserID(), memberB.getUserID(), anonUserID]){
			var rs = favoriteManager.getFavorites(userID, 'all', 'default');
			for(var row in rs){
				favoriteManager.deleteFavorite(row.favoriteID);
			}
		}
		$.getBean('user').loadBy(userid=memberA.getUserID(), siteid='default').delete();
		$.getBean('user').loadBy(userid=memberB.getUserID(), siteid='default').delete();
		$.getBean('content').loadBy(contentid=page.getContentID(), siteid='default').delete();
	}

	/*********************************** BDD SUITES ***********************************/

	function run(){

		describe("saveFavorite.cfm, anonymous visitor", function(){

			it("is refused and doesn't echo markup from favoriteName", function(){
				for(var name in markup){
					var result = callFavorites('saveFavorite.cfm', saveParams(name, page.getContentID(), anonUserID));
					expect(result.fileContent).notToInclude(name, 'markup echoed: ' & result.fileContent);
					expect(result.statusCode).toInclude('403', 'not refused: ' & result.fileContent);
				}
			});

			it("stores nothing, whatever userID it names", function(){
				for(var userID in [anonUserID, memberA.getUserID()]){
					var before = countFavorites(userID);
					callFavorites('saveFavorite.cfm', saveParams('Anything', page.getContentID(), userID));
					expect(countFavorites(userID)).toBe(before, 'a favorite was stored for ' & userID);
				}
			});

		});

		describe("saveFavorite.cfm, logged-in site member", function(){

			beforeEach(function(){
				variables.jarA = loginJar(memberA);
			});

			it("answers with JSON whose link shows the page's encoded menu title", function(){
				for(var name in markup){
					var result = callFavorites('saveFavorite.cfm', saveParams(name, page.getContentID(), memberA.getUserID()), jarA);
					expect(result.responseHeader['Content-Type']).toInclude('application/json');
					expect(result.fileContent).notToInclude(name, 'markup echoed: ' & result.fileContent);
					var data = deserializeJSON(result.fileContent);
					expect(data.link).toInclude('&lt;b&gt;' & suffix, data.link);
					expect(data.link).notToInclude('<b>');
				}
			});

			it("stores the favorite for the session's user, not the userID in the URL", function(){
				var beforeB = countFavorites(memberB.getUserID());
				var result = callFavorites('saveFavorite.cfm', saveParams('Anything', page.getContentID(), memberB.getUserID()), jarA);
				var data = deserializeJSON(result.fileContent);
				var favorite = favoriteManager.readFavorite(data.favoriteid);
				expect(favorite.getUserID()).toBe(memberA.getUserID());
				expect(countFavorites(memberB.getUserID())).toBe(beforeB);
			});

			it("refuses content that doesn't exist in the site", function(){
				var before = countFavorites(memberA.getUserID());
				var result = callFavorites('saveFavorite.cfm', saveParams('Anything', createUUID(), memberA.getUserID()), jarA);
				expect(result.statusCode).toInclude('403', result.fileContent);
				expect(countFavorites(memberA.getUserID())).toBe(before);
			});

			it("refuses a favorite type other than internal content", function(){
				var before = countFavorites(memberA.getUserID());
				var params = saveParams('Anything', page.getContentID(), memberA.getUserID());
				params.favoriteType = 'RSS';
				var result = callFavorites('saveFavorite.cfm', params, jarA);
				expect(result.statusCode).toInclude('403', result.fileContent);
				expect(countFavorites(memberA.getUserID())).toBe(before);
			});

			it("answers with strict JSON", function(){
				var result = callFavorites('saveFavorite.cfm', saveParams(page.getMenuTitle(), page.getContentID(), memberA.getUserID()), jarA);
				// The script parses the response with JSON.parse, which rejects the \' escape that deserializeJSON accepts.
				expect(result.fileContent).notToInclude("\'", 'not strict JSON: ' & result.fileContent);
			});

			it("still saves the current page as the favorites script sends it", function(){
				var before = countFavorites(memberA.getUserID());
				var result = callFavorites('saveFavorite.cfm', saveParams(page.getMenuTitle(), page.getContentID(), memberA.getUserID()), jarA);
				expect(result.statusCode).toInclude('200', result.fileContent);
				var data = deserializeJSON(result.fileContent);
				expect(data).toHaveKey('lid');
				expect(data).toHaveKey('favoriteid');
				expect(data.link).toInclude('deleteFavorite(');
				expect(countFavorites(memberA.getUserID())).toBe(before + 1);
				expect(favoriteManager.readFavorite(data.favoriteid).getFavorite()).toBe(page.getContentID());
			});

		});

		describe("deleteFavorite.cfm", function(){

			beforeEach(function(){
				variables.favoriteOfB = favoriteManager.saveFavorite('', memberB.getUserID(), 'default', page.getMenuTitle(), page.getContentID(), 'internal_content');
			});

			it("doesn't delete another user's favorite", function(){
				callFavorites('deleteFavorite.cfm', {favoriteID=favoriteOfB.getFavoriteID()});
				expect(favoriteExists(favoriteOfB.getFavoriteID())).toBeTrue('deleted by an anonymous visitor');
				callFavorites('deleteFavorite.cfm', {favoriteID=favoriteOfB.getFavoriteID()}, loginJar(memberA));
				expect(favoriteExists(favoriteOfB.getFavoriteID())).toBeTrue('deleted by another member');
			});

			it("still deletes the visitor's own favorite", function(){
				callFavorites('deleteFavorite.cfm', {favoriteID=favoriteOfB.getFavoriteID()}, loginJar(memberB));
				expect(favoriteExists(favoriteOfB.getFavoriteID())).toBeFalse();
			});

			it("doesn't let an anonymous visitor delete a favorite without an owner", function(){
				// favoriteBean.save() can't store an empty owner, but the column defaults to ''.
				var favoriteID = createUUID();
				queryExecute("
					insert into tusersfavorites (favoriteID, userID, favoriteName, favorite, type, siteID, dateCreated)
					values (:favoriteID, '', :favoriteName, :favorite, 'internal_content', 'default', :dateCreated)
				", {
					favoriteID = favoriteID,
					favoriteName = page.getMenuTitle(),
					favorite = page.getContentID(),
					dateCreated = {value = now(), cfsqltype = "cf_sql_timestamp"}
				});
				callFavorites('deleteFavorite.cfm', {favoriteID=favoriteID});
				expect(favoriteExists(favoriteID)).toBeTrue('deleted by an anonymous visitor');
				favoriteManager.deleteFavorite(favoriteID);
			});

		});

		describe("deleteRSSFavorite.cfm", function(){

			it("doesn't delete another user's RSS favorites", function(){
				var rss = favoriteManager.saveFavorite('', memberB.getUserID(), 'default', 'Feed', page.getContentID(), 'RSS');
				callFavorites('deleteRSSFavorite.cfm', {userID=memberB.getUserID(), siteID='default'});
				expect(favoriteExists(rss.getFavoriteID())).toBeTrue('deleted by an anonymous visitor');
				callFavorites('deleteRSSFavorite.cfm', {userID=memberB.getUserID(), siteID='default'}, loginJar(memberA));
				expect(favoriteExists(rss.getFavoriteID())).toBeTrue('deleted by another member');
			});

			it("still deletes the visitor's own RSS favorites", function(){
				var rss = favoriteManager.saveFavorite('', memberB.getUserID(), 'default', 'Feed', page.getContentID(), 'RSS');
				callFavorites('deleteRSSFavorite.cfm', {userID=memberB.getUserID(), siteID='default'}, loginJar(memberB));
				expect(favoriteExists(rss.getFavoriteID())).toBeFalse();
			});

		});

	}

	/*********************************** HELPERS ***********************************/

	private function makeMember(required string name){
		return $.getBean('user').set({
			siteid='default', type=2, isPublic=1,
			username='favspec_' & arguments.name & '_' & suffix, password=password,
			email='favspec_' & arguments.name & '_' & suffix & '@example.invalid', fname='Favorites', lname='Spec'
		}).save();
	}

	// The parameters the favorites script sends to saveFavorite.cfm.
	private struct function saveParams(required string name, required string location, required string userID){
		return {siteid='default', userID=arguments.userID, favoriteName=arguments.name, favoriteLocation=arguments.location, favoriteType='internal_content'};
	}

	private numeric function countFavorites(required string userID){
		return favoriteManager.getFavorites(arguments.userID, 'all', 'default').recordcount;
	}

	private boolean function favoriteExists(required string favoriteID){
		return favoriteManager.readFavorite(arguments.favoriteID).getQuery().recordcount > 0;
	}

	// GETs a favorites template with the jar's cookies.
	private function callFavorites(required string template, required struct params, struct jar={}){
		cfhttp(url=favoritesURL & arguments.template, method="get", result="local.result", timeout=30, throwonerror=false){
			for(var key in arguments.params){
				cfhttpparam(type="url", name=key, value=arguments.params[key]);
			}
			for(var name in arguments.jar){
				cfhttpparam(type="cookie", name=name, value=arguments.jar[name]);
			}
		}
		return result;
	}

	// A cookie jar for a site member who has logged in through the JSON API.
	private struct function loginJar(required member){
		var jar = {};
		callApi('findCurrentUser', {}, jar);
		var tokens = callApi('generateCSRFTokens', {context='login'}, jar);
		var login = callApi('login', {username=arguments.member.getUsername(), password=password, siteid='default', csrf_token=tokens.csrf_token, csrf_token_expires=tokens.csrf_token_expires}, jar);
		expect(serializeJSON(login)).toInclude('success', 'member login failed');
		return jar;
	}

	// POSTs a JSON API method with the jar's cookies, stores the cookies it sets and returns "data".
	private function callApi(required string method, required struct params, required struct jar){
		cfhttp(url=apiURL, method="post", result="local.result", timeout=30, throwonerror=false){
			cfhttpparam(type="formfield", name="method", value=arguments.method);
			for(var key in arguments.params){
				cfhttpparam(type="formfield", name=lCase(key), value=arguments.params[key]);
			}
			for(var name in arguments.jar){
				cfhttpparam(type="cookie", name=name, value=arguments.jar[name]);
			}
		}

		var setCookies = structKeyExists(result.responseHeader, 'Set-Cookie') ? result.responseHeader['Set-Cookie'] : [];
		if(isSimpleValue(setCookies)){
			setCookies = [setCookies];
		} else if(isStruct(setCookies)){
			var values = [];
			for(var k in setCookies){
				arrayAppend(values, setCookies[k]);
			}
			setCookies = values;
		}
		for(var setCookie in setCookies){
			var pair = listFirst(setCookie, ';');
			arguments.jar[trim(listFirst(pair, '='))] = listRest(pair, '=');
		}

		var response = deserializeJSON(result.fileContent);
		return structKeyExists(response, 'data') ? response.data : response;
	}

}
