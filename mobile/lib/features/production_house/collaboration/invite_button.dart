import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cineconnect/app/theme.dart';
import 'package:cineconnect/core/network/api_client.dart';
import 'package:cineconnect/features/production_house/data/models/project.dart';
import 'package:cineconnect/features/production_house/data/models/talent.dart';
import 'package:cineconnect/features/production_house/data/repositories/collaboration_repository.dart';
import 'package:cineconnect/features/production_house/projects/projects_provider.dart';
import 'collaborations_provider.dart';

class InviteButton extends ConsumerStatefulWidget {
  final Talent talent;

  const InviteButton({super.key, required this.talent});

  @override
  ConsumerState<InviteButton> createState() => _InviteButtonState();
}

class _InviteButtonState extends ConsumerState<InviteButton> {
  bool _busy = false;

  void _say(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _invite() async {
    setState(() => _busy = true);
    try {
      List<Project> eligible = const [];
      try {
        final projects = await ref.read(projectsProvider.future);
        eligible =
            projects.where((p) => p.status != ProjectStatus.completed).toList();
      } catch (_) {}
      if (!mounted) return;

      String? selectedProjectId;
      String chosenLabel = 'Direct Studio Collaboration';

      if (eligible.isEmpty) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dCtx) => AlertDialog(
            title: const Text('Invite to collaborate'),
            content: Text(
              'Send a direct collaboration invitation to ${widget.talent.fullName}?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dCtx).pop(false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(dCtx).pop(true),
                child: const Text('Send Invite'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      } else {
        final choice = await showModalBottomSheet<_InviteChoice>(
          context: context,
          builder: (_) => _ProjectPickerSheet(
            projects: eligible,
            talentName: widget.talent.fullName,
          ),
        );
        if (choice == null || !mounted) return;
        selectedProjectId = choice.project?.id;
        chosenLabel = choice.project?.title ?? 'Direct Studio Collaboration';
      }

      await ref.read(collaborationsProvider.notifier).invite(
            projectId: selectedProjectId,
            talentId: widget.talent.id,
            role: widget.talent.role,
          );
      if (!mounted) return;
      _say('Invitation sent to ${widget.talent.fullName} ($chosenLabel)');
    } on AlreadyInvitedException {
      if (mounted) _say('${widget.talent.fullName} is already invited');
    } catch (e) {
      if (mounted) {
        if (e is ApiException && e.message.isNotEmpty) {
          _say(e.message);
        } else {
          _say('Could not send the invitation');
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: _busy ? null : _invite,
      child: _busy
          ? const SizedBox(
              height: 22,
              width: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Text('Invite to collaborate'),
    );
  }
}

class _InviteChoice {
  final Project? project;
  const _InviteChoice(this.project);
}

class _ProjectPickerSheet extends StatelessWidget {
  final List<Project> projects;
  final String talentName;

  const _ProjectPickerSheet({
    required this.projects,
    required this.talentName,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Invite $talentName to...',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.bolt_rounded, color: AppColors.gold),
                    title: const Text(
                      'Direct Studio Collaboration',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: const Text(
                      'Invite directly without linking a project',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                    trailing: const Icon(Icons.chevron_right, color: AppColors.gold),
                    onTap: () =>
                        Navigator.of(context).pop(const _InviteChoice(null)),
                  ),
                  const Divider(height: 16),
                  for (final p in projects)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(p.title),
                      subtitle: Text(
                        p.status.label,
                        style: const TextStyle(color: AppColors.textMuted),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () =>
                          Navigator.of(context).pop(_InviteChoice(p)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}