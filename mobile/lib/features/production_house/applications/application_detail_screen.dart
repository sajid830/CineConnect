import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cineconnect/app/theme.dart';
import 'package:cineconnect/core/network/api_client.dart';
import 'package:cineconnect/features/production_house/data/models/application.dart';
import 'package:cineconnect/features/production_house/data/models/opportunity.dart';
import 'package:cineconnect/features/production_house/data/repositories/application_repository.dart';
import 'package:cineconnect/features/production_house/opportunities/opportunities_provider.dart';
import 'package:cineconnect/features/production_house/talent_discovery/talent_detail_screen.dart';
import 'package:cineconnect/features/production_house/talent_discovery/talent_provider.dart';
import 'application_status_badge.dart';
import 'applications_provider.dart';
import 'audition_video_player_dialog.dart';

class ApplicationDetailScreen extends ConsumerStatefulWidget {
  final String applicationId;

  const ApplicationDetailScreen({super.key, required this.applicationId});

  @override
  ConsumerState<ApplicationDetailScreen> createState() =>
      _ApplicationDetailScreenState();
}

class _ApplicationDetailScreenState
    extends ConsumerState<ApplicationDetailScreen> {
  bool _busy = false;
  bool _loadingResume = false;
  bool _loadingReel = false;

  Future<void> _viewResume(JobApplication application) async {
    setState(() => _loadingResume = true);
    try {
      final downloadUrl = await ref
          .read(applicationRepositoryProvider)
          .getResumeDownloadUrl(application.id);

      final uri = Uri.parse(downloadUrl);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        throw Exception('Could not open external PDF viewer');
      }
    } catch (e) {
      if (mounted) {
        String message = 'Could not open resume.';
        if (e is ApiException) {
          if (e.statusCode == 404) {
            message = 'Resume file not found or has been removed.';
          } else if (e.statusCode == 403) {
            message = 'You do not have permission to access this resume.';
          } else {
            message = e.message;
          }
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF3B1212),
            content: Text(
              message,
              style: const TextStyle(color: Color(0xFFFF8B8B)),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingResume = false);
    }
  }

  Future<void> _watchAuditionReel(
    JobApplication application,
    String opportunityTitle,
  ) async {
    setState(() => _loadingReel = true);
    try {
      final downloadUrl = await ref
          .read(applicationRepositoryProvider)
          .getReelDownloadUrl(application.id);

      if (!mounted) return;

      await showDialog(
        context: context,
        barrierDismissible: true,
        builder: (dialogCtx) => AuditionVideoPlayerDialog(
          downloadUrl: downloadUrl,
          candidateName: application.talent.fullName,
          projectTitle: opportunityTitle,
          onRefreshUrl: () => ref
              .read(applicationRepositoryProvider)
              .getReelDownloadUrl(application.id),
        ),
      );
    } catch (e) {
      if (mounted) {
        String message = 'Could not load audition video.';
        if (e is ApiException) {
          if (e.statusCode == 404) {
            message = 'Audition video not found or has been removed.';
          } else if (e.statusCode == 403) {
            message = 'You do not have permission to access this audition video.';
          } else {
            message = e.message;
          }
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF3B1212),
            content: Text(
              message,
              style: const TextStyle(color: Color(0xFFFF8B8B)),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingReel = false);
    }
  }

  Future<void> _changeStatus(JobApplication app, ApplicationStatus status) async {
    setState(() => _busy = true);
    try {
      await ref
          .read(applicationsProvider.notifier)
          .setStatus(widget.applicationId, status);
      final oppId = app.opportunityId;
      if (oppId != null && oppId.isNotEmpty) {
        ref.invalidate(opportunityApplicationsProvider(oppId));
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.surface,
            content: Text('Application marked as ${status.label}'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final message = e is ApiException
            ? e.message
            : 'Could not update the application';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmReject(JobApplication app) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reject this application?'),
        content: Text('Are you sure you want to reject ${app.talent.fullName}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              'Reject',
              style: TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _changeStatus(app, ApplicationStatus.rejected);
    }
  }

  List<Widget> _actions(JobApplication a) {
    final currentValue = a.status == ApplicationStatus.received ? null : a.status;

    return [
      DropdownButtonFormField<ApplicationStatus>(
        initialValue: currentValue,
        decoration: InputDecoration(
          labelText: 'Application Status Action',
          hintText: 'Select status (Accept / Reviewing / Shortlist / Reject)',
          prefixIcon: const Icon(Icons.assignment_turned_in_outlined, color: AppColors.gold),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
        items: const [
          DropdownMenuItem(
            value: ApplicationStatus.accepted,
            child: Text('Accept Application'),
          ),
          DropdownMenuItem(
            value: ApplicationStatus.underReview,
            child: Text('Reviewing Application'),
          ),
          DropdownMenuItem(
            value: ApplicationStatus.shortlisted,
            child: Text('Shortlist Application'),
          ),
          DropdownMenuItem(
            value: ApplicationStatus.rejected,
            child: Text(
              'Reject Application',
              style: TextStyle(color: AppColors.error),
            ),
          ),
        ],
        onChanged: _busy
            ? null
            : (selected) {
                if (selected == null || selected == a.status) return;
                if (selected == ApplicationStatus.rejected) {
                  _confirmReject(a);
                } else {
                  _changeStatus(a, selected);
                }
              },
      ),
      if (a.status == ApplicationStatus.accepted ||
          a.status == ApplicationStatus.shortlisted) ...[
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => context.push(
            '/ph-chat?collaborationId=${a.talent.id}',
          ),
          icon: const Icon(Icons.chat_bubble_outline, size: 18),
          label: const Text('Contact Candidate'),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final appAsync = ref.watch(applicationDetailProvider(widget.applicationId));
    final cachedList = ref.watch(applicationsProvider).valueOrNull;
    final opportunities = ref.watch(opportunitiesProvider).maybeWhen(
          data: (list) => list,
          orElse: () => <Opportunity>[],
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Applicant Profile & Review')),
      body: appAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Could not load this application'),
              TextButton(
                onPressed: () =>
                    ref.invalidate(applicationDetailProvider(widget.applicationId)),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
        data: (fetched) {
          final a = fetched ??
              cachedList
                  ?.where((x) => x.id == widget.applicationId)
                  .firstOrNull;
          if (a == null) {
            return const Center(child: Text('Application not found'));
          }
          final t = a.talent;
          final d = a.appliedAt;
          final opportunityTitle = a.opportunityTitle ??
              opportunities
                  .where((o) => o.id == a.opportunityId)
                  .map((o) => o.title)
                  .firstOrNull ??
              'Casting Call';
          final fullTalentAsync = ref.watch(talentDetailProvider(t.id));

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Application Summary & Review Actions Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                opportunityTitle,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.gold,
                                ),
                              ),
                            ),
                            ApplicationStatusBadge(status: a.status),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Applied on ${d.day}/${d.month}/${d.year}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                        if (a.coverLetter.trim().isNotEmpty) ...[
                          const SizedBox(height: 14),
                          const Text(
                            'Cover Letter / Pitch',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(a.coverLetter),
                        ],
                        const SizedBox(height: 16),
                        ..._actions(a),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 2. Complete Talent Profile (Follow, Invite Collaborators, Portfolio, Posts, Reels)
                  fullTalentAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (_, __) => TalentProfileBody(
                      talent: t,
                      embedded: true,
                    ),
                    data: (fullTalent) => TalentProfileBody(
                      talent: fullTalent,
                      embedded: true,
                    ),
                  ),

                  // Audition Media Attachments
                  if (a.reelUrl != null || a.resumeUrl != null) ...[
                    const SizedBox(height: 24),
                    const Text(
                      'Audition Attachments',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 10),
                    if (a.reelUrl != null) ...[
                      InkWell(
                        onTap: (_loadingReel || _busy)
                            ? null
                            : () => _watchAuditionReel(a, opportunityTitle),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.gold, width: 1.2),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: AppColors.gold.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(
                                  Icons.play_circle_fill_rounded,
                                  color: AppColors.gold,
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: const [
                                    Text(
                                      'Audition Self-Tape Video',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      'Watch candidate audition tape with in-app playback',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (_loadingReel)
                                const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.gold,
                                  ),
                                )
                              else
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  color: AppColors.gold,
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (a.resumeUrl != null) ...[
                      InkWell(
                        onTap: (_loadingResume || _busy)
                            ? null
                            : () => _viewResume(a),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(
                                  Icons.picture_as_pdf_rounded,
                                  color: AppColors.gold,
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: const [
                                    Text(
                                      'Resume / CV (PDF)',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      'Open authorized PDF in document viewer',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (_loadingResume)
                                const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.gold,
                                  ),
                                )
                              else
                                const Icon(
                                  Icons.open_in_new_rounded,
                                  color: AppColors.textMuted,
                                  size: 20,
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}