import 'profile.dart';

typedef FriendPreview = ({List<Profile> people, int total});
typedef Friendship = ({String status, String senderId});
typedef FriendRequest = ({Profile profile, Friendship friendship});

abstract interface class FriendsRepository {
  Future<FriendPreview> preview(String user);
  Future<List<Profile>> list(String user);
  Future<List<Profile>> search(
    String user,
    String query, {
    required int offset,
    required int limit,
  });
  Future<List<FriendRequest>> requests(
    String user, {
    required bool incoming,
    required int offset,
    required int limit,
  });
  Future<Friendship?> relationship(String user, String other);
  Future<void> request(String user, String other);
  Future<void> respond(String user, String other, bool accept);
  Future<void> remove(String user, String other);
}
