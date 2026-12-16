/**
* Security regression tests for user accounts populated from request data.
*
* The JSON API save method and the edit-profile handlers remove isPublic, type,
* groupID and s2 from the top level of the request data before they call
* set() on a user bean. set() dispatches every key to the matching public
* setter, and setAllValues()/setAddedObjectValues() used to accept a whole
* struct, so the same fields nested under allValues or addedObjectValues got
* past that removal. A site member could make their account a system user and
* add any group whose ID they knew, such as the site's Admin group. setValue()
* now ignores those two keys on every bean.
*
* The specs populate a site member's own account the way those handlers do,
* after the top-level removal: with only the nested fields. They check the
* bean, the saved account (memberships come from tusersmemb on reload) and
* userManager.update(), which the profile handler uses. The controls show
* that ordinary profile changes and a top-level groupID still apply.
*
* Fixtures are a dedicated system group (standing in for the Admin group) and
* a site member, both deleted in afterAll. Callers are switched through
* session.mura.memberships: 'S2' (super user) to create fixtures, empty for a
* member without privileges, as userManager's s2 reset checks.
*/
component extends="testbox.system.BaseSpec" {

	/*********************************** LIFE CYCLE Methods ***********************************/

	function beforeAll() {
		session.siteid = 'default';
		param name="session.mura" default={};
		param name="session.mura.memberships" default="";
		variables.originalMemberships = session.mura.memberships;
		session.mura.memberships = 'S2';

		variables.suffix = left(createUUID(), 8);

		var group = application.serviceFactory.getBean('user');
		group.set({
			siteid = 'default',
			type = 1,
			isPublic = 0,
			groupname = 'Bulk setter spec group ' & variables.suffix
		}).save();
		variables.groupID = group.getUserID();

		var member = application.serviceFactory.getBean('user');
		member.set({
			siteid = 'default',
			type = 2,
			isPublic = 1,
			username = 'bulksetterspec' & variables.suffix,
			password = 'Spec-Passw0rd!' & variables.suffix,
			email = 'bulksetterspec' & variables.suffix & '@example.invalid',
			fname = 'Bulk',
			lname = 'Setter'
		}).save();
		variables.memberID = member.getUserID();

		session.mura.memberships = '';
	}

	function afterAll() {
		session.mura.memberships = 'S2';
		application.serviceFactory.getBean('user').loadBy(userid = variables.memberID, siteid = 'default').delete();
		application.serviceFactory.getBean('user').loadBy(userid = variables.groupID, siteid = 'default').delete();
		session.mura.memberships = variables.originalMemberships;
	}

	private any function loadMember() {
		return application.serviceFactory.getBean('user').loadBy(userid = variables.memberID, siteid = 'default');
	}

	// The member's own request data after the handlers' top-level removal:
	// only identity fields at the top level, the protected fields nested.
	private struct function nestedRequestData(required string bulkSetterKey) {
		var data = {userid = variables.memberID, siteid = 'default'};
		data[arguments.bulkSetterKey] = {
			userid = variables.memberID,
			siteid = 'default',
			type = 2,
			username = 'bulksetterspec' & variables.suffix,
			email = 'bulksetterspec' & variables.suffix & '@example.invalid',
			isPublic = 0,
			groupID = variables.groupID,
			s2 = 1
		};
		return data;
	}

	private void function expectOrdinaryMember(required any user, string context = '') {
		expect(arguments.user.getIsPublic()).toBe(1, "isPublic must stay 1 #arguments.context#");
		expect(arguments.user.getS2()).toBe(0, "s2 must stay 0 #arguments.context#");
		expect(listFindNoCase(arguments.user.getGroupID(), variables.groupID)).toBe(0, "the group must not be added #arguments.context#");
	}

	/*********************************** BDD SUITES ***********************************/

	function run() {

		describe("user accounts populated from request data with nested bulk-setter keys", function() {

			beforeEach(function() {
				session.mura.memberships = '';
			});

			describe("on the bean", function() {

				it("ignores isPublic, groupID and s2 nested under addedObjectValues", function() {
					var user = loadMember().set(nestedRequestData('addedObjectValues'));

					expectOrdinaryMember(user, "(addedObjectValues)");
				});

				it("ignores the same fields nested under allValues and keeps the loaded account", function() {
					var user = loadMember().set(nestedRequestData('allValues'));

					expectOrdinaryMember(user, "(allValues)");
					expect(user.getFname()).toBe('Bulk', "allValues must not reset the loaded account");
				});

			});

			describe("when saved by a member without privileges", function() {

				it("does not make the member a system user or add the group (save, addedObjectValues)", function() {
					loadMember().set(nestedRequestData('addedObjectValues')).save();

					expectOrdinaryMember(loadMember(), "after save");
				});

				it("does not make the member a system user or add the group (save, allValues)", function() {
					loadMember().set(nestedRequestData('allValues')).save();

					expectOrdinaryMember(loadMember(), "after save");
				});

				it("does not make the member a system user or add the group (userManager.update)", function() {
					application.serviceFactory.getBean('userManager').update(nestedRequestData('addedObjectValues'));

					expectOrdinaryMember(loadMember(), "after userManager.update");
				});

			});

			describe("controls", function() {

				it("still saves an ordinary profile change", function() {
					var user = loadMember().set({userid = variables.memberID, siteid = 'default', fname = 'Changed'}).save();

					expect(structIsEmpty(user.getErrors())).toBeTrue();
					expect(loadMember().getFname()).toBe('Changed');
					loadMember().set({fname = 'Bulk'}).save();
				});

				// System groups only keep system users (userDAO.clearBadMemberships), so an
				// administrator sets isPublic and groupID together, at the top level.
				it("still applies a top-level isPublic and groupID, which the API only passes for callers allowed to set them", function() {
					session.mura.memberships = 'S2';

					loadMember().set({userid = variables.memberID, siteid = 'default', isPublic = 0, groupID = variables.groupID}).save();
					var user = loadMember();
					expect(user.getIsPublic()).toBe(0, "a top-level isPublic must still apply");
					expect(listFindNoCase(user.getGroupID(), variables.groupID)).toBeGT(0, "a top-level groupID must still add the membership");

					loadMember().set({userid = variables.memberID, siteid = 'default', isPublic = 1, groupID = ''}).save();
					expectOrdinaryMember(loadMember(), "after cleanup");
				});

			});

		});

	}

}
