import 'package:flutter/material.dart';

import '../models/workspace_models.dart';
import '../services/api_service.dart';

class MemberProfileScreen extends StatefulWidget {
  const MemberProfileScreen({
    super.key,
    required this.api,
    required this.member,
  });

  final ApiService api;
  final GroupMember member;

  @override
  State<MemberProfileScreen> createState() => _MemberProfileScreenState();
}

class _MemberProfileScreenState extends State<MemberProfileScreen> {
  AppUser? _profile;
  List<WorkGroup> _groups = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final values = await Future.wait([
        widget.api.publicProfile(widget.member.userId),
        widget.api.groups(),
      ]);
      if (!mounted) return;
      setState(() {
        _profile = values[0] as AppUser;
        _groups = values[1] as List<WorkGroup>;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Не удалось загрузить профиль пользователя';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Профиль участника'),
          actions: [
            IconButton(
              tooltip: 'Обновить профиль',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text(_error!))
                : _profileView(),
      );

  Widget _profileView() {
    final profile = _profile!;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: const Color(0xFFDCE4DC)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 31,
                    backgroundColor: const Color(0xFFD7E8D8),
                    child: Text(
                      _initials(profile.name),
                      style: const TextStyle(
                        color: Color(0xFF24543F),
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile.name,
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          profile.userId,
                          style: const TextStyle(color: Color(0xFF68756E)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _InfoRow(label: 'Основная почта', value: profile.email),
            if (profile.workEmails.isNotEmpty)
              _InfoRow(
                label: 'Рабочие почты',
                value: profile.workEmails.join('\n'),
              ),
            if (profile.phone != null && profile.phone!.isNotEmpty)
              _InfoRow(label: 'Телефон', value: profile.phone!),
            if (profile.position != null && profile.position!.isNotEmpty)
              _InfoRow(label: 'Должность', value: profile.position!),
            if (profile.department != null && profile.department!.isNotEmpty)
              _InfoRow(label: 'Отдел', value: profile.department!),
            const SizedBox(height: 20),
            if (_groups.any((group) => group.canInvite))
              FilledButton.icon(
                key: const Key('invite-from-profile'),
                onPressed: _inviteToGroup,
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Пригласить в рабочую группу'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _inviteToGroup() async {
    final inviteableGroups = _groups.where((group) => group.canInvite).toList();
    if (inviteableGroups.isEmpty) {
      _message('Нет рабочих групп, где вам разрешено приглашать участников');
      return;
    }

    final selected = await showDialog<WorkGroup>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Выберите рабочую группу'),
        children: [
          for (final group in inviteableGroups)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, group),
              child: Text(group.name),
            ),
        ],
      ),
    );
    if (selected == null) return;

    try {
      await widget.api.inviteToGroup(selected.id, widget.member.userId);
      _message('Приглашение отправлено в группу «${selected.name}»');
    } on ApiException catch (error) {
      _message(error.message);
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFDCE4DC))),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 150,
              child:
                  Text(label, style: const TextStyle(color: Color(0xFF68756E))),
            ),
            Expanded(
              child: Text(
                value,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
}

String _initials(String value) {
  final parts = value
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .take(2);
  if (parts.isEmpty) return '?';
  return parts
      .map((part) => String.fromCharCode(part.runes.first).toUpperCase())
      .join();
}
