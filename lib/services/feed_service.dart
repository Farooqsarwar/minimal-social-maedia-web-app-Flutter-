import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../mdel/posts.dart';

class FeedService {
  final SupabaseClient _supabase = Supabase.instance.client;

  /// Get feed posts (people you follow + people who follow you + yourself)
  Future<List<Post>> getFeedPosts({
    required int page,
    required int pageSize,
  }) async {
    final currentUserId = _supabase.auth.currentUser?.id;
    if (currentUserId == null) return [];

    final start = page * pageSize;
    final end = start + pageSize - 1;

    try {
      // Users you follow
      final followingResponse = await _supabase
          .from('follows')
          .select('followed_id')
          .eq('follower_id', currentUserId);

      // Users who follow you
      final followersResponse = await _supabase
          .from('follows')
          .select('follower_id')
          .eq('followed_id', currentUserId);

      final visibleUserIds = <String>{};

      for (final row in (followingResponse as List)) {
        visibleUserIds.add(row['followed_id'] as String);
      }
      for (final row in (followersResponse as List)) {
        visibleUserIds.add(row['follower_id'] as String);
      }

      // Always include yourself
      visibleUserIds.add(currentUserId);

      if (visibleUserIds.isEmpty) return [];

      final response = await _supabase
          .from('posts')
          .select('''
            *,
            users!inner(id, username, profile_pic, role, is_public)
          ''')
          .inFilter('user_id', visibleUserIds.toList())
          .order('created_at', ascending: false)
          .range(start, end);

      return _buildPostsWithLikes(response as List, currentUserId);
    } catch (e) {
      debugPrint('Error fetching feed posts: $e');
      return [];
    }
  }

  /// Like a post (Supabase trigger updates posts.likes_count)


  /// Get a single post with user + like status
  Future<Post?> getPost(String postId) async {
    final currentUserId = _supabase.auth.currentUser?.id;

    try {
      final response = await _supabase
          .from('posts')
          .select('''
            *,
            users!inner(id, username, profile_pic, role, is_public)
          ''')
          .eq('id', postId)
          .maybeSingle();

      if (response == null) return null;

      final posts =
      await _buildPostsWithLikes([response], currentUserId);
      return posts.isNotEmpty ? posts.first : null;
    } catch (e) {
      debugPrint('Error getting post: $e');
      return null;
    }
  }

  /// Get all posts for a specific user
  Future<List<Post>> getUserPosts(String userId) async {
    final currentUserId = _supabase.auth.currentUser?.id;

    try {
      final response = await _supabase
          .from('posts')
          .select('''
            *,
            users!inner(id, username, profile_pic, role, is_public)
          ''')
          .eq('user_id', userId)
          .order('created_at', ascending: false);

      return _buildPostsWithLikes(response as List, currentUserId);
    } catch (e) {
      debugPrint('Error getting user posts: $e');
      return [];
    }
  }

  /// Add a comment (trigger updates posts.comments_count)
  Future<void> addComment(String postId, String text) async {
    final currentUserId = _supabase.auth.currentUser?.id;
    if (currentUserId == null) throw Exception('User not authenticated');

    try {
      await _supabase.from('comments').insert({
        'post_id': postId,
        'user_id': currentUserId,
        'comment_text': text,
        'created_at': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      debugPrint('Error adding comment: $e');
      rethrow;
    }
  }

  /// Get comments for a post
  Future<List<Map<String, dynamic>>> getComments(String postId) async {
    try {
      final response = await _supabase
          .from('comments')
          .select('''
            *,
            users!inner(id, username, profile_pic)
          ''')
          .eq('post_id', postId)
          .order('created_at', ascending: false);

      return (response as List)
          .map((e) => e as Map<String, dynamic>)
          .toList();
    } catch (e) {
      debugPrint('Error getting comments: $e');
      return [];
    }
  }

  /// Delete a comment (your own)
  Future<void> deleteComment(String commentId) async {
    final currentUserId = _supabase.auth.currentUser?.id;
    if (currentUserId == null) throw Exception('User not authenticated');

    try {
      await _supabase
          .from('comments')
          .delete()
          .eq('id', commentId)
          .eq('user_id', currentUserId);
    } catch (e) {
      debugPrint('Error deleting comment: $e');
      rethrow;
    }
  }

  /// Helper to build Post objects with isLiked set for current user
  Future<List<Post>> _buildPostsWithLikes(
      List<dynamic> response,
      String? currentUserId,
      ) async {
    if (response.isEmpty) return [];

    final postIds =
    response.map((row) => row['id'] as String).toList();

    Set<String> likedPostIds = {};
    if (currentUserId != null &&
        currentUserId.isNotEmpty &&
        postIds.isNotEmpty) {
      try {
        final likesResponse = await _supabase
            .from('likes')
            .select('post_id')
            .eq('user_id', currentUserId)
            .inFilter('post_id', postIds);

        likedPostIds = (likesResponse as List)
            .map((l) => l['post_id'] as String)
            .toSet();
      } catch (e) {
        debugPrint('Error fetching like status: $e');
      }
    }

    final posts = <Post>[];
    for (final row in response) {
      final userData = row['users'] ?? {};
      final postId = row['id'] as String;

      posts.add(Post(
        id: postId,
        userId: row['user_id'],
        username: userData['username'] ?? 'Unknown',
        userProfilePic: userData['profile_pic'],
        title: row['title'] ?? '',
        caption: row['caption'] ?? '',
        imageUrl: row['image_url'] ?? '',
        taggedPeople: List<String>.from(row['tagged_people'] ?? []),
        likesCount: row['likes_count'] ?? 0,
        commentsCount: row['comments_count'] ?? 0,
        createdAt: DateTime.parse(row['created_at']),
        updatedAt: DateTime.parse(row['updated_at']),
        isLiked: likedPostIds.contains(postId),
      ));
    }
    return posts;
  }
}