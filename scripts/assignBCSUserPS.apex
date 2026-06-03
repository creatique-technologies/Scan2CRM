PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'BCS_User' LIMIT 1];
List<User> sysAdmins = [SELECT Id FROM User WHERE Profile.Name = 'System Administrator' AND IsActive = true];
List<PermissionSetAssignment> psas = new List<PermissionSetAssignment>();
for (User u : sysAdmins) {
    psas.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id));
}
if (!psas.isEmpty()) {
    Database.insert(psas, false);
}
System.debug('Assigned BCS_User permission set to ' + psas.size() + ' System Administrator(s).');
