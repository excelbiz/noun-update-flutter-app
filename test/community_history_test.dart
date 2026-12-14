import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:noun_update_student_app/screens/community/community_vault.dart';

void main() {
  test('received chats survive reopening and each student clears only their own history', () async {
    final directory = await Directory.systemTemp.createTemp('noun-chat-test-');
    addTearDown(() => directory.delete(recursive: true));
    const room = 'general', fileId = 'b156545aac9214d4116ce894dfb102d8';
    final vault = await CommunityVault.fromAppDirectory(directory, '41');
    final other = await CommunityVault.fromAppDirectory(directory, '42');
    final message = {'id': fileId, 'text': 'Saved study chat'};
    await vault.saveRoom(room, {
      'cursor': 92,
      'messages': [message],
    });
    await other.saveRoom(room, {
      'cursor': 92,
      'messages': [message],
    });
    await vault.storeAttachment(room, fileId, Uint8List.fromList([1, 2, 3]));
    await vault.rememberChat(room, {'pinned': true, 'seen': 92});

    final reopened = await CommunityVault.fromAppDirectory(directory, '41');
    expect((await reopened.room(room))['messages'], [message]);
    expect(await reopened.attachment(room, fileId).readAsBytes(), [1, 2, 3]);
    expect((await reopened.chats())[room], containsPair('pinned', true));
    await reopened.clearChat(room, 92);

    expect(await reopened.room(room), {'cursor': 92, 'messages': []});
    expect(await reopened.attachment(room, fileId).exists(), isFalse);
    expect((await other.room(room))['messages'], [message]);
    await reopened.saveRoom(room, {
      'cursor': 93,
      'messages': [
        {'text': 'New after clearing'},
      ],
    });
    expect((await reopened.room(room))['messages'], [
      {'text': 'New after clearing'},
    ]);
  });
}
