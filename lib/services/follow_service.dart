import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FollowService {
  final SupabaseClient _supabase = Supabase.instance.client;

  // Get current user ID helper
  String? get _currentUserId => _supabase.auth.currentUser?.id;

  // ==================== KEY FEED METHOD ====================

  /// Returns a list of User IDs for the "Combined Feed"
  /// Includes:
  /// 1. Users I follow
  /// 2. Users who follow me
  /// 3. Myself
  Future<List<String>> getFeedUserIds() async {
    if (_currentUserId == null) return [];

    try {
      // 1. Get who I follow
      final followingResponse = await _supabase
          .from('follows')
          .select('followed_id')
          .eq('follower_id', _currentUserId!);

      // 2. Get who follows me
      final followersResponse = await _supabase
          .from('follows')
          .select('follower_id')
          .eq('followed_id', _currentUserId!);

      // 3. Combine into a unique Set
      final Set<String> ids = {};

      // Add users I follow
      if (followingResponse != null) {
        ids.addAll(
          (followingResponse as List).map((e) => e['followed_id'] as String),
        );
      }

      // Add users who follow me
      if (followersResponse != null) {
        ids.addAll(
          (followersResponse as List).map((e) => e['follower_id'] as String),
        );
      }

      // Add myself
      ids.add(_currentUserId!);

      return ids.toList();
    } catch (e) {
      debugPrint('Error fetching feed user IDs: $e');
      // On error, at least return current user so app doesn't crash
      return [_currentUserId!];
    }
  }

  // ==================== FOLLOW / UNFOLLOW ====================

  /// Follow a user
  Future<bool> followUser(String followedId) async {
    if (_currentUserId == null) throw Exception('User not authenticated');
    if (_currentUserId == followedId) throw Exception('Cannot follow yourself');

    try {
      await _supabase.from('follows').insert({
        'follower_id': _currentUserId,
        'followed_id': followedId,
        'created_at': DateTime.now().toIso8601String(),
      });
      return true;
    } on PostgrestException catch (e) {
      // Handle duplicate follow (already following)
      if (e.code == '23505') {
        return false;
      }
      debugPrint('Error following user: ${e.message}');
      rethrow;
    } catch (e) {
      debugPrint('Error following user: $e');
      rethrow;
    }
  }

  /// Unfollow a user
  Future<bool> unfollowUser(String followedId) async {
    if (_currentUserId == null) throw Exception('User not authenticated');

    try {
      await _supabase
          .from('follows')
          .delete()
          .eq('follower_id', _currentUserId!)
          .eq('followed_id', followedId);
      return true;
    } catch (e) {
      debugPrint('Error unfollowing user: $e');
      rethrow;
    }
  }

  /// Toggle follow status
  Future<bool> toggleFollow(String userId) async {
    final following = await isFollowing(userId);
    if (following) {
      await unfollowUser(userId);
      return false; // Now not following
    } else {
      await followUser(userId);
      return true; // Now following
    }
  }

  // ==================== CHECK FOLLOW STATUS ====================

  Future<bool> isFollowing(String followedId) async {
    if (_currentUserId == null) return false;
    try {
      final response = await _supabase
          .from('follows')
          .select('id')
          .eq('follower_id', _currentUserId!)
          .eq('followed_id', followedId)
          .maybeSingle();
      return response != null;
    } catch (e) {
      return false;
    }
  }

  Future<bool> isFollowedBy(String followerId) async {
    if (_currentUserId == null) return false;
    try {
      final response = await _supabase
          .from('follows')
          .select('id')
          .eq('follower_id', followerId)
          .eq('followed_id', _currentUserId!)
          .maybeSingle();
      return response != null;
    } catch (e) {
      return false;
    }
  }

  // ==================== COUNTS (Dynamic) ====================

  Future<int> getFollowerCount(String userId) async {
    try {
      final response = await _supabase
          .from('follows')
          .select('*')
          .eq('followed_id', userId)
          .count(CountOption.exact);
      return response.count;
    } catch (e) {
      debugPrint('Error counting followers: $e');
      return 0;
    }
  }

  Future<int> getFollowingCount(String userId) async {
    try {
      final response = await _supabase
          .from('follows')
          .select('*')
          .eq('follower_id', userId)
          .count(CountOption.exact);
      return response.count;
    } catch (e) {
      debugPrint('Error counting following: $e');
      return 0;
    }
  }

  Future<Map<String, int>> getFollowCounts(String userId) async {
    final results = await Future.wait([
      getFollowerCount(userId),
      getFollowingCount(userId),
    ]);
    return {
      'followers': results[0],
      'following': results[1],
    };
  }

  // ==================== LIST METHODS ====================

  Map<String, dynamic>? _parseUser(Map<String, dynamic> item) {
    final user = item['users'] as Map<String, dynamic>?;
    if (user == null) return null;
    return {
      'id': user['id'],
      'username': user['username'],
      'profile_pic': user['profile_pic'],
      'bio': user['bio'],
      'followed_at': item['created_at'],
    };
  }

  Future<List<Map<String, dynamic>>> getFollowers(String userId) async {
    try {
      final response = await _supabase
          .from('follows')
          .select('''
            created_at,
            users!follows_follower_id_fkey (id, username, profile_pic, bio)
          ''')
          .eq('followed_id', userId)
          .order('created_at', ascending: false);

      return (response as List)
          .map((item) => _parseUser(item as Map<String, dynamic>))
          .whereType<Map<String, dynamic>>()
          .toList();
    } catch (e) {
      debugPrint('Error getting followers: $e');
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> getFollowing(String userId) async {
    try {
      final response = await _supabase
          .from('follows')
          .select('''
            created_at,
            users!follows_followed_id_fkey (id, username, profile_pic, bio)
          ''')
          .eq('follower_id', userId)
          .order('created_at', ascending: false);

      return (response as List)
          .map((item) => _parseUser(item as Map<String, dynamic>))
          .whereType<Map<String, dynamic>>()
          .toList();
    } catch (e) {
      debugPrint('Error getting following: $e');
      return [];
    }
  }

  // ==================== RECOMMENDATIONS (Updated) ====================

  Future<List<Map<String, dynamic>>> getFollowRecommendations({int limit = 10}) async {
    if (_currentUserId == null) return [];
    try {
      // 1. Get IDs I already follow
      final followingResponse = await _supabase
          .from('follows')
          .select('followed_id')
          .eq('follower_id', _currentUserId!);

      final followingIds = (followingResponse as List)
          .map((e) => e['followed_id'] as String)
          .toList();

      // 2. Exclude myself and people I follow
      final excludeIds = [_currentUserId!, ...followingIds];

      // Format IDs for SQL: wrap in quotes to be safe
      final excludeString = excludeIds.map((id) => '"$id"').join(',');

      // 3. Fetch users:
      // - NOT in excluded list
      // - Role is EITHER 'creator' OR 'consumer'
      final response = await _supabase
          .from('users')
          .select('id, username, profile_pic, bio, role')
          .not('id', 'in', '($excludeString)')
          .inFilter('role', ['creator', 'consumer']) // <--- Key Change Here
          .limit(limit);

      return (response as List).cast<Map<String, dynamic>>();
    } catch (e) {
      debugPrint('Error getting recommendations: $e');
      return [];
    }
  }
}