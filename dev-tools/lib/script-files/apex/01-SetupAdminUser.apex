/**
 * 01-SetupAdminUser.apex
 *
 * Prepares the scratch org's admin user so the rest of the build can proceed.
 *
 * Files in this directory run in FILENAME ORDER, hence the numeric prefix.
 * Ordering is load-bearing: this one has to run before anything that creates a
 * portal user, because a user without a UserRole cannot own a portal account
 * and the failure message does not say so.
 *
 * Every script here must be IDEMPOTENT. They run on every scratch org build,
 * including re-runs against an org that is already half-built.
 */

// A fresh scratch org's admin user has no role. Several platform features —
// portal user creation, role-based sharing, forecasting — fail without one,
// usually with an error that names something else entirely.
User currentUser = [
    SELECT Id, UserRoleId, Country, CountryCode, LocaleSidKey, LanguageLocaleKey
    FROM User
    WHERE Id = :UserInfo.getUserId()
    LIMIT 1
];

if (currentUser.UserRoleId == null) {
    List<UserRole> roles = [SELECT Id FROM UserRole WHERE PortalType = 'None' LIMIT 1];

    if (roles.isEmpty()) {
        // No role hierarchy exists yet in a bare org — create the root.
        UserRole root = new UserRole(Name = 'Executive', DeveloperName = 'Executive');
        insert root;
        currentUser.UserRoleId = root.Id;
    } else {
        currentUser.UserRoleId = roles[0].Id;
    }
    System.debug('Assigning UserRole to admin user.');
}

// State and Country picklists are enabled in the scratch definition, and any
// record insert that touches an address will fail if the running user has no
// country set. Cheap to set, obscure to debug.
if (String.isBlank(currentUser.CountryCode)) {
    currentUser.Country = 'United States';
    currentUser.CountryCode = 'US';
}

update currentUser;

System.debug('Admin user setup complete for ' + UserInfo.getUserName());
