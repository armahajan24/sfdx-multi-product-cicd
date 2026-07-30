/**
 * 02-CreateReferenceData.apex
 *
 * Creates org scaffolding that data files cannot: records that must be created
 * through platform APIs, or that need triggers and flows to fire.
 *
 * WHEN TO USE APEX INSTEAD OF data/*.json — the decision rule from docs/11:
 *
 *   Use setup Apex when
 *     - the record must run through triggers, flows, or validation to be correct
 *     - it is a setup object a tree import cannot create (ContentWorkspace,
 *       Group, UserRole, custom settings, queues)
 *     - it depends on runtime state (the running user, the org id, today's date)
 *     - creating it needs branching logic
 *
 *   Use data/*.json when
 *     - it is plain transactional data with a stable shape
 *     - a non-developer should be able to change it
 *     - you want the same records in several orgs, byte for byte
 *
 * IDEMPOTENT. Runs on every build. Query before you insert, always.
 */

// --- A content library, which tree import cannot create -------------------
final String LIBRARY_NAME = 'Shared Content Library';

List<ContentWorkspace> existing = [
    SELECT Id FROM ContentWorkspace WHERE Name = :LIBRARY_NAME LIMIT 1
];

if (existing.isEmpty()) {
    insert new ContentWorkspace(
        Name = LIBRARY_NAME,
        DeveloperName = 'Shared_Content_Library',
        Description = 'Created by scratch org setup.'
    );
    System.debug('Created content library: ' + LIBRARY_NAME);
} else {
    System.debug('Content library already present, skipping.');
}

// --- A public group used by sharing rules ---------------------------------
final String GROUP_NAME = 'Internal Users';

List<Group> groups = [
    SELECT Id FROM Group WHERE DeveloperName = 'Internal_Users' AND Type = 'Regular' LIMIT 1
];

Id groupId;
if (groups.isEmpty()) {
    Group g = new Group(Name = GROUP_NAME, DeveloperName = 'Internal_Users');
    insert g;
    groupId = g.Id;
    System.debug('Created public group: ' + GROUP_NAME);
} else {
    groupId = groups[0].Id;
}

// Add the running user to it, if not already a member.
List<GroupMember> members = [
    SELECT Id FROM GroupMember
    WHERE GroupId = :groupId AND UserOrGroupId = :UserInfo.getUserId()
    LIMIT 1
];

if (members.isEmpty()) {
    insert new GroupMember(GroupId = groupId, UserOrGroupId = UserInfo.getUserId());
    System.debug('Added admin user to ' + GROUP_NAME);
}

System.debug('Reference data setup complete.');
