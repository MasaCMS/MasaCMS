/**
* Tests for the entity names accepted by the JSON API save() and delete().
*
* Both methods may only work on a per-request entity bean: a transient bean
* that extends mura.bean.bean. Names of singletons (core services, the global
* configuration, add-on services) and of objects that are not beans must be
* rejected with invalidParameters (HTTP 400), and the shared object must not
* change. A probe key shows whether request values reached it.
*
* The controls show that real entities still pass the name check: an anonymous
* save stops at the CSRF check (invalidTokens), and a super user with valid
* tokens can save a category.
*/
component extends="testbox.system.BaseSpec" {

	/*********************************** LIFE CYCLE Methods ***********************************/

	function beforeAll() {
		session.siteid = 'default';
		variables.$ = application.serviceFactory.getBean('$').init('default');
		variables.apiUtility = $.siteConfig().getApi('json','v1');
		variables.configBean = application.serviceFactory.getBean('configBean');
		variables.probeKey = 'jsonApiSaveProbe';
		variables.probeValue = 'changed-by-request';

		application.serviceFactory.getBean('configBean').registerModelDir(dir="/muraWRM/core/tests/resources/model",siteid="default");

		param name="session.mura" default={};
		param name="session.mura.memberships" default="";
		variables.originalMemberships = session.mura.memberships;
		session.mura.memberships = '';

		variables.endpoint = "http://localhost:" & getPageContext().getRequest().getLocalPort() & "/index.cfm/_api/json/v1/default/";
	}

	private function resetRequestState() {
		structDelete(form, probeKey);
		structDelete(form, 'name');
		structDelete(form, 'csrf_token');
		structDelete(form, 'csrf_token_expires');
		configBean.removeValue(probeKey);
		application.serviceFactory.getBean('testSharedBean').removeValue(probeKey);
		session.mura.memberships = '';
	}

	function afterAll() {
		resetRequestState();
		session.mura.memberships = variables.originalMemberships;
	}

	/*********************************** HELPERS ***********************************/

	private string function saveErrorType(required string entityName) {
		try {
			apiUtility.save(siteid='default', entityname=arguments.entityName);
		} catch (any e) {
			return e.type;
		}
		return '';
	}

	private void function useSuperUserWithTokens(required string context) {
		session.mura.memberships = 'S2';
		var tokens = $.generateCSRFTokens(context=arguments.context);
		form.csrf_token = tokens.token;
		form.csrf_token_expires = tokens.expires;
	}

	/*********************************** BDD SUITES ***********************************/

	function run() {

		describe("JSON API save() and delete() entity name checks", function() {

			afterEach(function() {
				resetRequestState();
			});

			describe("save() rejects names that are not per-request entity beans", function() {

				it("rejects the global configuration bean and leaves it unchanged", function() {
					form[probeKey] = probeValue;

					expect(saveErrorType('configBean')).toBe('invalidParameters');
					expect(configBean.valueExists(probeKey)).toBeFalse();
				});

				it("rejects the global configuration bean regardless of case", function() {
					form[probeKey] = probeValue;

					expect(saveErrorType('CONFIGBEAN')).toBe('invalidParameters');
					expect(configBean.valueExists(probeKey)).toBeFalse();
				});

				it("rejects the global configuration bean for a super user with valid tokens", function() {
					form[probeKey] = probeValue;
					useSuperUserWithTokens('new');

					expect(saveErrorType('configBean')).toBe('invalidParameters');
					expect(configBean.valueExists(probeKey)).toBeFalse();
				});

				it("rejects core singleton services", function() {
					for (var name in ['settingsManager', 'utility', 'contentRenderer']) {
						expect(saveErrorType(name)).toBe('invalidParameters', name);
					}
				});

				it("rejects names that are aliases of singletons", function() {
					for (var name in ['permission', 'eventManager', 'contentGateway']) {
						expect(saveErrorType(name)).toBe('invalidParameters', name);
					}
				});

				it("rejects an add-on singleton that extends mura.bean.bean and leaves it unchanged", function() {
					form[probeKey] = probeValue;

					expect(saveErrorType('testSharedBean')).toBe('invalidParameters');
					expect(application.serviceFactory.getBean('testSharedBean').valueExists(probeKey)).toBeFalse();
				});

				it("rejects an add-on service", function() {
					expect(saveErrorType('testService')).toBe('invalidParameters');
				});

				it("rejects transient objects that are not beans", function() {
					expect(saveErrorType('catNav')).toBe('invalidParameters');
				});

				it("rejects names that are not registered at all", function() {
					expect(saveErrorType('noSuchEntityName')).toBe('invalidParameters');
				});

			});

			describe("delete() rejects names that are not per-request entity beans", function() {

				it("rejects the global configuration bean", function() {
					expect(function(){
						apiUtility.delete(entityName='configBean', id=createUUID(), siteid='default');
					}).toThrow(type="invalidParameters");
				});

				it("rejects an add-on service", function() {
					expect(function(){
						apiUtility.delete(entityName='testService', id=createUUID(), siteid='default');
					}).toThrow(type="invalidParameters");
				});

			});

			describe("every API route rejects a singleton name for an anonymous request", function() {

				it("rejects the name on the method-call route with HTTP 400", function() {
					cfhttp(url=endpoint & "?method=save&siteid=default&entityname=configBean&#probeKey#=#probeValue#", method="get", result="local.httpResult", timeout=30, throwonerror=false);

					expect(val(httpResult.statusCode)).toBe(400, httpResult.fileContent);
					expect(configBean.valueExists(probeKey)).toBeFalse();
				});

				it("rejects the name on the REST save route with HTTP 400", function() {
					cfhttp(url=endpoint & "configBean", method="post", result="local.httpResult", timeout=30, throwonerror=false) {
						cfhttpparam(type="formfield", name=probeKey, value=probeValue);
					}

					expect(val(httpResult.statusCode)).toBe(400, httpResult.fileContent);
					expect(configBean.valueExists(probeKey)).toBeFalse();
				});

				it("rejects the plural form of the name on the REST save route with HTTP 400", function() {
					cfhttp(url=endpoint & "configBeans", method="post", result="local.httpResult", timeout=30, throwonerror=false) {
						cfhttpparam(type="formfield", name=probeKey, value=probeValue);
					}

					expect(val(httpResult.statusCode)).toBe(400, httpResult.fileContent);
					expect(configBean.valueExists(probeKey)).toBeFalse();
				});

				it("rejects the name on the REST delete route with HTTP 400", function() {
					cfhttp(url=endpoint & "configBean/" & createUUID(), method="delete", result="local.httpResult", timeout=30, throwonerror=false);

					expect(val(httpResult.statusCode)).toBe(400, httpResult.fileContent);
				});

			});

			describe("save() still accepts real entities", function() {

				it("lets anonymous saves of core and add-on entities reach the CSRF check", function() {
					for (var name in ['category', 'contentnav', 'testWidget', 'testRemoteProbe']) {
						expect(saveErrorType(name)).toBe('invalidTokens', name);
					}
				});

				it("accepts a bean that extends the base bean through another mapping", function() {
					expect(saveErrorType('testAltMappingProbe')).toBe('invalidTokens');
				});

				it("lets a super user save a category", function() {
					var name = 'apiSaveControl-' & left(hash(createUUID()), 8);
					var category = '';

					// Normally set by processRequest(); save() reads it when building the response.
					var hadRequestMode = structKeyExists(request, 'muraAPIRequestMode');
					param name="request.muraAPIRequestMode" default="json";
					useSuperUserWithTokens('new');
					form.name = name;

					try {
						apiUtility.save(siteid='default', entityname='category');
						category = $.getBean('category').loadBy(name=name, siteid='default');

						expect(category.exists()).toBeTrue();
					} finally {
						if (!hadRequestMode) {
							structDelete(request, 'muraAPIRequestMode');
						}
						if (isObject(category) && category.exists()) {
							category.delete();
						}
					}
				});

			});

		});

	}

}
