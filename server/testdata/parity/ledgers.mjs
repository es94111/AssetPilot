export function ledgers(group) {
  const primary = '/api/ledgers/{{ledger}}';
  const management = { status: 200, anonymous: 401, viewer: 403 };
  // The seed includes a personal ledger, two shared ledgers, an invitation and one audit entry.
  group('listLedgers', 'GET', '/api/ledgers', {
    status: 200, anonymous: 401, invalid: { path: '/api/ledgers?ledgerId=missing', status: 200 },
    // The owner moved to Tokyo above. Only the personal ledger follows the user.
    expect: { '/0/timezone': 'Asia/Taipei', '/2/isPersonal': true, '/2/timezone': 'Asia/Tokyo' },
  });
  for (const [name, suffix] of [
    ['listLedgerMembers', 'members'], ['listLedgerInvitations', 'invitations'], ['listLedgerAudit', 'audit'],
  ]) {
    group(name, 'GET', primary + '/' + suffix, {
      status: 200, anonymous: 401, invalid: { path: '/api/ledgers/missing/' + suffix, status: 404 },
    });
  }
  // Viewers can create an independent ledger, but cannot administer the original one.
  group('createLedger', 'POST', '/api/ledgers', {
    status: 201, anonymous: 401, viewer: 201, body: { name: '家用帳本' },
    save: { newLedger: '/id' }, viewerSave: { viewerLedger: '/id' },
    invalid: { body: { name: '   ' }, status: 400 },
  });
  group('inviteLedgerMember', 'POST', primary + '/members', {
    ...management, status: 201, save: { invitation: '/id' },
    body: { email: 'invitee@example.test', role: 'editor' },
    invalid: { body: { email: 'bad', role: 'editor' }, status: 400 },
  });
  group('revokeLedgerInvitation', 'DELETE', primary + '/invitations', {
    ...management, body: { invitationId: '{{invitation}}' }, invalid: { body: {}, status: 400 },
  });
  group('acceptLedgerInvitation', 'POST', '/api/ledgers/invitations/accept', {
    ...management, role: 'guest', body: { token: '{{invitationToken}}' },
    invalid: { body: { token: 'bad' }, status: 404 },
  });
  group('updateLedgerMemberRole', 'PATCH', primary + '/members', {
    ...management, body: { userId: 'guest', role: 'editor' },
    invalid: { body: { userId: 'guest', role: 'owner' }, status: 400 },
  });
  group('removeLedgerMember', 'DELETE', primary + '/members', {
    ...management, body: { userId: 'guest' }, invalid: { body: { userId: 'owner' }, status: 400 },
  });
  // Use another ledger so later API cases retain their original roles.
  group('transferLedgerOwnership', 'POST', '/api/ledgers/{{handoff}}/transfer', {
    ...management, ledger: '{{handoff}}', body: { userId: 'admin' },
    invalid: { body: { userId: 'owner' }, status: 400 },
  });
  group('leaveLedger', 'POST', '/api/ledgers/{{handoff}}/leave', {
    ...management, ledger: '{{handoff}}', viewer: 200,
    invalid: { path: '/api/ledgers/missing/leave', status: 404 },
  });
}
