import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:cineconnect/app/theme.dart';
import 'package:cineconnect/core/models/craft_models.dart';
import 'package:cineconnect/core/network/api_client.dart';
import 'package:cineconnect/core/network/api_endpoints.dart';
import 'package:cineconnect/core/utils/formatters.dart';
import 'package:cineconnect/features/production_house/applications/audition_video_player_dialog.dart';
import 'package:cineconnect/features/production_house/data/models/company_profile.dart';
import 'package:cineconnect/features/production_house/data/models/opportunity.dart';
import 'package:cineconnect/features/production_house/data/models/project.dart';
import 'package:cineconnect/features/profile/followers_list_sheet.dart';
import 'package:cineconnect/shared/widgets/app_card.dart';
import 'package:cineconnect/shared/widgets/empty_state.dart';
import 'package:cineconnect/shared/widgets/initials_avatar.dart';

/// Public Production House Profile view for Talent and peers.
/// Supports viewing studio bio, Follow/Following toggle, clickable Followers/Following,
/// plus Posts, Reels, and active Projects/Jobs.
class PublicCompanyProfileScreen extends StatefulWidget {
  /// Accepts either a ProductionHouse ID or a User ID.
  final String houseId;

  const PublicCompanyProfileScreen({super.key, required this.houseId});

  @override
  State<PublicCompanyProfileScreen> createState() =>
      _PublicCompanyProfileScreenState();
}

class _PublicCompanyProfileScreenState
    extends State<PublicCompanyProfileScreen> {
  final ApiClient _client = ApiClient();

  bool _loading = true;
  String? _error;

  CompanyProfile? _profile;
  bool _isFollowing = false;
  int _followersCount = 0;
  int _followingCount = 0;
  bool _togglingFollow = false;

  int _activeTab = 0; // 0: Posts, 1: Reels, 2: Projects & Jobs
  List<CineFeedPost> _posts = [];
  List<CineReelItem> _reels = [];
  List<Project> _projects = [];
  List<Opportunity> _opportunities = [];

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final res = await _client.get(
        ApiEndpoints.productionHouseDetails(widget.houseId),
      );
      if (res is! Map<String, dynamic>) {
        throw ApiException(statusCode: 404, message: 'Production house not found');
      }

      final profile = CompanyProfile.fromJson(res);
      final isFollowing = res['is_following'] == true;
      final followers = (res['followers_count'] as num?)?.toInt() ??
          profile.followersCount;
      final following = (res['following_count'] as num?)?.toInt() ??
          profile.followingCount;

      final targetUserId = profile.userId ?? '';
      final targetHouseId = profile.id;

      // Load Posts, Reels, Projects, and Opportunities in parallel
      final futures = await Future.wait([
        targetUserId.isNotEmpty
            ? _safeGetList(ApiEndpoints.userPosts(targetUserId))
            : Future.value(<dynamic>[]),
        targetUserId.isNotEmpty
            ? _safeGetList(
                ApiEndpoints.reelsCollection,
                queryParams: {'user_id': targetUserId},
              )
            : Future.value(<dynamic>[]),
        targetHouseId.isNotEmpty
            ? _safeGetList(
                '${ApiEndpoints.productionHousesCollection}/$targetHouseId/projects',
              )
            : Future.value(<dynamic>[]),
        targetHouseId.isNotEmpty
            ? _safeGetList(
                '${ApiEndpoints.productionHousesCollection}/$targetHouseId/opportunities',
              )
            : Future.value(<dynamic>[]),
      ]);

      if (!mounted) return;
      setState(() {
        _profile = profile;
        _isFollowing = isFollowing;
        _followersCount = followers;
        _followingCount = following;
        _posts = futures[0]
            .whereType<Map<String, dynamic>>()
            .map(CineFeedPost.fromJson)
            .toList();
        _reels = futures[1]
            .whereType<Map<String, dynamic>>()
            .map(CineReelItem.fromJson)
            .toList();
        _projects = futures[2]
            .whereType<Map<String, dynamic>>()
            .map(Project.fromJson)
            .toList();
        _opportunities = futures[3]
            .whereType<Map<String, dynamic>>()
            .map(Opportunity.fromJson)
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : 'Could not load studio profile';
        _loading = false;
      });
    }
  }

  Future<List<dynamic>> _safeGetList(
    String path, {
    Map<String, dynamic>? queryParams,
  }) async {
    try {
      final res = await _client.get(path, queryParams: queryParams);
      if (res is List) return res;
      if (res is Map && res['items'] is List) return res['items'] as List;
    } catch (_) {}
    return [];
  }

  Future<void> _refreshFollowCounts() async {
    final uid = _profile?.userId;
    if (uid == null || uid.isEmpty) return;
    try {
      final res = await _client.get(ApiEndpoints.followStatus(uid));
      if (res is Map<String, dynamic> && mounted) {
        setState(() {
          _isFollowing = res['is_following'] == true;
          _followersCount =
              (res['followers_count'] as num?)?.toInt() ?? _followersCount;
          _followingCount =
              (res['following_count'] as num?)?.toInt() ?? _followingCount;
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleFollow() async {
    final uid = _profile?.userId;
    if (uid == null || uid.isEmpty || _togglingFollow) return;

    setState(() {
      _togglingFollow = true;
      _isFollowing = !_isFollowing;
      _followersCount = _isFollowing
          ? _followersCount + 1
          : (_followersCount > 0 ? _followersCount - 1 : 0);
    });

    try {
      final res = await _client.post(ApiEndpoints.toggleFollow(uid));
      if (res is Map<String, dynamic> && mounted) {
        setState(() {
          _isFollowing = res['is_following'] == true;
          _followersCount =
              (res['followers_count'] as num?)?.toInt() ?? _followersCount;
          _followingCount =
              (res['following_count'] as num?)?.toInt() ?? _followingCount;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isFollowing = !_isFollowing;
          _followersCount = _isFollowing
              ? _followersCount + 1
              : (_followersCount > 0 ? _followersCount - 1 : 0);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update follow status: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _togglingFollow = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _profile?.companyName.isNotEmpty == true
        ? _profile!.companyName
        : 'Production House';

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null || _profile == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.business_outlined,
                          size: 48,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _error ?? 'Production house not found',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppColors.textMuted),
                        ),
                        const SizedBox(height: 14),
                        ElevatedButton(
                          onPressed: _loadAll,
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  color: AppColors.gold,
                  onRefresh: _loadAll,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHeader(_profile!),
                        const SizedBox(height: 20),
                        _buildTabBar(),
                        const SizedBox(height: 16),
                        if (_activeTab == 0)
                          _buildProjectsAndJobsTab()
                        else if (_activeTab == 1)
                          _buildPostsTab()
                        else
                          _buildReelsTab(),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
    );
  }

  Widget _buildHeader(CompanyProfile profile) {
    final uid = profile.userId ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: profile.logoUrl != null && profile.logoUrl!.isNotEmpty
              ? CircleAvatar(
                  radius: 44,
                  backgroundImage: NetworkImage(profile.logoUrl!),
                  backgroundColor: AppColors.surface,
                )
              : InitialsAvatar(initials: profile.initials, radius: 44),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                profile.companyName,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (profile.isVerified) ...const [
              SizedBox(width: 6),
              Icon(Icons.verified, color: AppColors.gold, size: 20),
            ],
          ],
        ),
        if (profile.specialization.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            profile.specialization,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, color: AppColors.gold),
          ),
        ],
        if (profile.location.isNotEmpty) ...[
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.location_on_outlined,
                size: 15,
                color: AppColors.textMuted,
              ),
              const SizedBox(width: 4),
              Text(
                profile.location,
                style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),

        // Stats Row: Posts | Followers | Following
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _statItem('${_posts.length}', 'Posts', null),
            _statItem(
              '$_followersCount',
              'Followers',
              uid.isEmpty
                  ? null
                  : () => FollowersListSheet.show(
                        context,
                        targetUserId: uid,
                        userName: profile.companyName,
                        initialType: FollowListType.followers,
                        followersCount: _followersCount,
                        followingCount: _followingCount,
                        onFollowCountChanged: _refreshFollowCounts,
                      ),
            ),
            _statItem(
              '$_followingCount',
              'Following',
              uid.isEmpty
                  ? null
                  : () => FollowersListSheet.show(
                        context,
                        targetUserId: uid,
                        userName: profile.companyName,
                        initialType: FollowListType.following,
                        followersCount: _followersCount,
                        followingCount: _followingCount,
                        onFollowCountChanged: _refreshFollowCounts,
                      ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Follow Button (Talent cannot initiate direct messages to Production Houses)
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: uid.isEmpty ? null : _toggleFollow,
                icon: Icon(
                  _isFollowing ? Icons.check : Icons.person_add_alt_1,
                  size: 18,
                ),
                label: Text(_isFollowing ? 'Following' : 'Follow'),
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      _isFollowing ? AppColors.surface : AppColors.gold,
                  foregroundColor:
                      _isFollowing ? AppColors.textPrimary : Colors.black,
                  side: _isFollowing
                      ? const BorderSide(color: AppColors.border)
                      : BorderSide.none,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            if (uid.isNotEmpty &&
                (Supabase.instance.client.auth.currentUser
                            ?.userMetadata?['account_type']
                            ?.toString()
                            .toLowerCase() ??
                        'talent') !=
                    'talent') ...[
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      context.push('/ph-chat?collaborationId=$uid'),
                  icon: const Icon(Icons.chat_bubble_outline, size: 18),
                  label: const Text('Message'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ],
          ],
        ),

        if (profile.description.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Text(
            'About Studio',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            profile.description,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ],
      ],
    );
  }

  Widget _statItem(String count, String label, VoidCallback? onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          children: [
            Text(
              count,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.gold,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabBar() {
    final labels = [
      'Jobs & Projects (${_projects.length + _opportunities.length})',
      'Posts (${_posts.length})',
      'Reels (${_reels.length})',
    ];
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: List.generate(labels.length, (i) {
          final active = _activeTab == i;
          return Expanded(
            child: InkWell(
              onTap: () => setState(() => _activeTab = i),
              borderRadius: BorderRadius.circular(9),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: active
                      ? AppColors.gold.withValues(alpha: 0.16)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  border: active ? Border.all(color: AppColors.gold) : null,
                ),
                child: Text(
                  labels[i],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.bold : FontWeight.normal,
                    color: active ? AppColors.gold : AppColors.textMuted,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildPostsTab() {
    if (_posts.isEmpty) {
      return const EmptyState(
        message: 'No posts published by this studio yet.',
        icon: Icons.article_outlined,
      );
    }
    return Column(
      children: _posts.map((post) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (post.contentText.isNotEmpty)
                  Text(
                    post.contentText,
                    style: const TextStyle(fontSize: 14),
                  ),
                if (post.mediaUrl != null && post.mediaUrl!.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      post.mediaUrl!.trim(),
                      headers: const {'ngrok-skip-browser-warning': 'true'},
                      width: double.infinity,
                      height: 200,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.favorite_border,
                      size: 14,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${post.likes}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(width: 16),
                    const Icon(
                      Icons.comment_outlined,
                      size: 14,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${post.comments}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildReelsTab() {
    if (_reels.isEmpty) {
      return const EmptyState(
        message: 'No reels uploaded by this studio yet.',
        icon: Icons.movie_filter_outlined,
      );
    }
    return Column(
      children: _reels.map((reel) {
        final videoSrc = reel.playbackUrl ?? reel.mediaUrl;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppCard(
            padding: const EdgeInsets.all(14),
            onTap: videoSrc != null && videoSrc.isNotEmpty
                ? () {
                    showDialog(
                      context: context,
                      builder: (_) => AuditionVideoPlayerDialog(
                        downloadUrl: videoSrc,
                        candidateName: _profile?.companyName ?? 'Studio',
                        projectTitle: reel.title,
                      ),
                    );
                  }
                : null,
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: AppColors.gold.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.gold),
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: AppColors.gold,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        reel.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      if (reel.craftSpecialty.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          reel.craftSpecialty,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.gold),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildProjectsAndJobsTab() {
    if (_projects.isEmpty && _opportunities.isEmpty) {
      return const EmptyState(
        message: 'No active projects or casting calls from this studio yet.',
        icon: Icons.work_outline,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_opportunities.isNotEmpty) ...[
          const Text(
            'Open Casting Calls & Jobs',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.gold,
            ),
          ),
          const SizedBox(height: 8),
          ..._opportunities.map(
            (opp) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      opp.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${opp.roleType ?? opp.title} · ${opp.purpose ?? "Production"} · ${opp.requiredMembers} needed',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                    if (opp.requirements.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        opp.requirements,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (_projects.isNotEmpty) ...[
          const Text(
            'Production Projects',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.gold,
            ),
          ),
          const SizedBox(height: 8),
          ..._projects.map(
            (proj) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      proj.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${proj.projectType ?? "Production"} · Starts ${formatDate(proj.startDate)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                    if (proj.description.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        proj.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
