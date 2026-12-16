/**
* Security tests for the OAuth consent module (core/modules/v1/oauth) and
* oauthClient.generateToken().
*
* The consent page is the browser step of the implicit and authorization_code
* flows. It must only be shown to a logged-in user, must never reveal a web
* service's client secret, and a token it issues must belong to the user who
* gave consent, never to the web service's Connected Account.
*
* The module is requested over HTTP from the running app, the way the front
* end loads it, with separate cookie jars: an anonymous visitor, and a site
* member without admin rights.
* A request that is turned away by the login check gets a JSON "redirect" to
* the login page; a client the consent page doesn't serve gets the module's
* "Invalid grant_type variable." message. Both are asserted explicitly, so a
* request that fails for an unrelated reason doesn't count as blocked.
*/
component extends="testbox.system.BaseSpec"{

	/*********************************** LIFE CYCLE Methods ***********************************/

	function beforeAll(){
		session.siteid = 'default';
		variables.$ = application.serviceFactory.getBean('$').init('default');

		variables.baseURL = "http://localhost:" & getPageContext().getRequest().getLocalPort() & "/index.cfm/_api/";
		variables.apiURL = baseURL & "json/v1/default/";
		variables.restURL = baseURL & "rest/v1/default/";
		variables.callbackURL = "http://localhost/oauth-consent-spec-callback";
		variables.suffix = lCase(left(replace(createUUID(), '-', '', 'all'), 10));
		variables.memberPassword = 'Consent-Spec-' & suffix & '!';

		// The account a web service acts as when it uses its own credentials.
		variables.serviceAccount = $.getBean('user').set({
			siteid='default', type=2, isPublic=0,
			username='oauthspec_svc_' & suffix, password='Svc-Spec-' & suffix & '!',
			email='oauthspec_svc_' & suffix & '@example.invalid', fname='OAuth', lname='Service'
		}).save();

		// A site member without any admin rights.
		variables.member = $.getBean('user').set({
			siteid='default', type=2, isPublic=1,
			username='oauthspec_member_' & suffix, password=memberPassword,
			email='oauthspec_member_' & suffix & '@example.invalid', fname='OAuth', lname='Member'
		}).save();

		variables.clients = {};
		// Each grant type with a Connected Account, as the admin form can leave it.
		for(var granttype in ['basic','client_credentials','password','implicit','authorization_code']){
			clients[granttype] = makeClient(granttype, serviceAccount.getUserID());
		}
		// A browser-flow client set up the normal way, without a Connected Account.
		clients['authorization_code_plain'] = makeClient('authorization_code', '');
	}

	function afterAll(){
		for(var key in variables.clients){
			$.getBean('oauthClient').loadBy(clientid=clients[key].getClientID()).delete();
		}
		$.getBean('user').loadBy(userid=member.getUserID(), siteid='default').delete();
		$.getBean('user').loadBy(userid=serviceAccount.getUserID(), siteid='default').delete();
	}

	/*********************************** BDD SUITES ***********************************/

	function run(){

		describe("OAuth consent page, anonymous visitor", function(){

			it("is sent to the login page", function(){
				var data = callApi('processAsyncObject', {object='oauth', grant_type='client_credentials', client_id=clients.client_credentials.getClientID()}, newJar());
				expect(data).toHaveKey('redirect', serializeJSON(data));
				expect(data.redirect).toInclude('display=login');
			});

			it("is always sent to the login page and never sees a client secret, for every grant type", function(){
				for(var granttype in ['basic','client_credentials','password','implicit','authorization_code']){
					var webService = clients[granttype];
					var data = callApi('processAsyncObject', {object='oauth', returnURL='/', grant_type=granttype, client_id=webService.getClientID(), redirect_uri=callbackURL}, newJar());
					var body = serializeJSON(data);
					expect(body).notToInclude(webService.getClientSecret(), granttype & ': ' & body);
					expect(body).notToInclude('client_secret', granttype);
					expect(data).toHaveKey('redirect', granttype & ': ' & body);
					expect(data.redirect).toInclude('display=login');
				}
			});

			it("gets an empty module on the login view itself, so a module in a side region can't loop", function(){
				var webService = clients.client_credentials;
				var data = callApi('processAsyncObject', {object='oauth', display='login', returnURL='/', grant_type='client_credentials', client_id=webService.getClientID()}, newJar());
				var body = serializeJSON(data);
				expect(data).notToHaveKey('redirect', body);
				expect(body).notToInclude(webService.getClientSecret());
				expect(body).notToInclude('accept-app-form');
				expect(body).notToInclude('client_secret');
			});

			it("can't accept consent or get a token", function(){
				for(var extra in [{returnURL='/'}, {returnURL='/', display='login'}]){
					var webService = clients.implicit;
					var jar = newJar();
					var tokensBefore = countTokens(webService);
					var params = {object='oauth', response_type='token', client_id=webService.getClientID(), redirect_uri=callbackURL, accept='true', nonce=''};
					structAppend(params, extra);
					structAppend(params, csrfTokens(webService.getClientID(), jar));
					var data = callApi('processAsyncObject', params, jar);
					var body = serializeJSON(data);
					expect(body).notToInclude('access_token', body);
					expect(countTokens(webService)).toBe(tokensBefore, 'a token was issued: ' & body);
				}
			});

		});

		describe("OAuth consent page, logged-in site member", function(){

			beforeEach(function(){
				variables.memberJar = newJar();
				var params = {username=member.getUsername(), password=memberPassword, siteid='default'};
				structAppend(params, csrfTokens('login', memberJar));
				var login = callApi('login', params, memberJar);
				expect(serializeJSON(login)).toInclude('success', 'member login failed');
			});

			it("gets the consent form for a browser-flow client without its client secret", function(){
				for(var granttype in ['implicit','authorization_code']){
					var webService = clients[granttype];
					var data = callApi('processAsyncObject', {object='oauth', grant_type=granttype, client_id=webService.getClientID(), redirect_uri=callbackURL}, memberJar);
					var body = serializeJSON(data);
					expect(body).toInclude('accept-app-form', granttype & ': ' & body);
					expect(body).notToInclude(webService.getClientSecret(), granttype);
					expect(body).notToInclude('client_secret', granttype);
				}
			});

			it("gets no consent page and no client secret for a client that doesn't use the browser flow", function(){
				for(var granttype in ['basic','client_credentials','password']){
					var webService = clients[granttype];
					var data = callApi('processAsyncObject', {object='oauth', grant_type=granttype, client_id=webService.getClientID()}, memberJar);
					var body = serializeJSON(data);
					expect(body).toInclude('Invalid grant_type', granttype & ': ' & body);
					expect(body).notToInclude(webService.getClientSecret(), granttype);
					expect(body).notToInclude('accept-app-form', granttype);
				}
			});

			it("gets an implicit token for their own account when they accept", function(){
				var webService = clients.implicit;
				var params = {object='oauth', response_type='token', client_id=webService.getClientID(), redirect_uri=callbackURL, accept='true', nonce=''};
				structAppend(params, csrfTokens(webService.getClientID(), memberJar));
				var data = callApi('processAsyncObject', params, memberJar);
				expect(data).toHaveKey('redirect', serializeJSON(data));
				expect(data.redirect).toInclude('access_token=');

				var token = urlDecode(reReplace(data.redirect, '.*[?&]access_token=([^&]*).*', '\1'));
				var stored = $.getBean('oauthToken').loadBy(token=token);
				expect(stored.exists()).toBeTrue();
				expect(stored.getUserID()).toBe(member.getUserID());
				expect(currentRestUser(token)).toBe(member.getUsername());
			});

			it("completes the authorization_code flow for a client without a Connected Account", function(){
				var webService = clients.authorization_code_plain;
				var params = {object='oauth', response_type='code', client_id=webService.getClientID(), redirect_uri=callbackURL, accept='true', nonce='n1', state='s1'};
				structAppend(params, csrfTokens(webService.getClientID(), memberJar));
				var data = callApi('processAsyncObject', params, memberJar);
				expect(data).toHaveKey('redirect', serializeJSON(data));
				expect(data.redirect).toInclude('code=');

				var code = urlDecode(reReplace(data.redirect, '.*[?&]code=([^&]*).*', '\1'));
				cfhttp(url=restURL & "oauth2", method="get", result="local.exchange", timeout=30, throwonerror=false){
					cfhttpparam(type="url", name="grant_type", value="authorization_code");
					cfhttpparam(type="url", name="client_id", value=webService.getClientID());
					cfhttpparam(type="url", name="client_secret", value=webService.getClientSecret());
					cfhttpparam(type="url", name="code", value=code);
					cfhttpparam(type="url", name="redirect_uri", value=callbackURL);
				}
				var response = deserializeJSON(exchange.fileContent);
				expect(response).toHaveKey('access_token', exchange.fileContent);
				expect(currentRestUser(response.access_token)).toBe(member.getUsername());
			});

		});

		describe("oauthClient.generateToken()", function(){

			it("refuses to issue a token without a user for the browser and password grant types", function(){
				for(var granttype in ['implicit','authorization_code','password']){
					var webService = clients[granttype];
					var tokensBefore = countTokens(webService);
					expect(function(){
						webService.generateToken(granttype=granttype, userid='');
					}).toThrow(message=granttype);
					expect(countTokens(webService)).toBe(tokensBefore, granttype);
				}
			});

			it("still issues client_credentials tokens for the web service's Connected Account", function(){
				var token = clients.client_credentials.generateToken(granttype='client_credentials');
				expect(token.exists()).toBeTrue();
				expect(token.getUserID()).toBe(serviceAccount.getUserID());
			});

			it("issues browser-flow tokens for the user it is given", function(){
				var token = clients.implicit.generateToken(granttype='implicit', userid=member.getUserID());
				expect(token.getUserID()).toBe(member.getUserID());
			});

		});

	}

	/*********************************** HELPERS ***********************************/

	private function makeClient(required string granttype, required string userid){
		return $.getBean('oauthClient').set({
			clientid=createUUID(),
			siteid='default',
			name='oauth-consent-spec-' & granttype & '-' & suffix,
			granttype=arguments.granttype,
			userid=arguments.userid,
			// Only the browser flows have a redirect URL; the admin form leaves it empty for the others.
			redirecturl=listFind('implicit,authorization_code', arguments.granttype) ? callbackURL : ''
		}).save();
	}

	private function countTokens(required webService){
		return $.getBean('oauthToken').getFeed().where().prop('clientid').isEQ(webService.getClientID()).getQuery().recordcount;
	}

	// A cookie jar for one visitor; the first request creates its session.
	private struct function newJar(){
		var jar = {};
		callApi('findCurrentUser', {}, jar);
		return jar;
	}

	private struct function csrfTokens(required string context, required struct jar){
		var data = callApi('generateCSRFTokens', {context=arguments.context}, arguments.jar);
		return {csrf_token=data.csrf_token, csrf_token_expires=data.csrf_token_expires};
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

	private string function currentRestUser(required string token){
		cfhttp(url=restURL & "?method=findCurrentUser", method="get", result="local.result", timeout=30, throwonerror=false){
			cfhttpparam(type="header", name="Authorization", value="Bearer " & arguments.token);
		}
		var response = deserializeJSON(result.fileContent);
		return structKeyExists(response, 'data') && isStruct(response.data) && structKeyExists(response.data, 'username') ? response.data.username : result.statusCode;
	}

}
