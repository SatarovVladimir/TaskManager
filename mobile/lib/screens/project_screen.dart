import 'package:flutter/material.dart';

import '../models/workspace_models.dart';
import '../services/api_service.dart';
import 'task_chat_sheet.dart';

class ProjectScreen extends StatefulWidget {
  const ProjectScreen({
    super.key,
    required this.api,
    required this.project,
    required this.group,
    required this.currentUser,
    required this.groupMembers,
    required this.myMembership,
    required this.onBack,
  });

  final ApiService api;
  final ProjectSummary project;
  final WorkGroup group;
  final AppUser currentUser;
  final List<GroupMember> groupMembers;
  final GroupMember myMembership;
  final VoidCallback onBack;

  @override
  State<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends State<ProjectScreen> {
  List<WorkTask> _tasks = [];
  List<ProjectMember> _members = [];
  bool _loading = true;
  String? _error;

  bool get _isAdmin => widget.myMembership.isAdmin;
  bool get _canCreate =>
      _isAdmin || widget.myMembership.permissions.contains('task.create');
  bool get _canEdit =>
      _isAdmin || widget.myMembership.permissions.contains('task.edit');
  bool get _canDelete =>
      _isAdmin || widget.myMembership.permissions.contains('task.delete');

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
        widget.api.tasks(widget.project.id),
        widget.api.projectMembers(widget.project.id),
      ]);
      if (!mounted) {
        return;
      }
      setState(() {
        _tasks = values[0] as List<WorkTask>;
        _members = values[1] as List<ProjectMember>;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Не удалось загрузить проект';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 20, 12),
            child: Row(children: [
              IconButton(
                tooltip: 'Назад к проектам',
                onPressed: widget.onBack,
                icon: const Icon(Icons.arrow_back),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.project.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    if (widget.project.description.isNotEmpty)
                      Text(widget.project.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Color(0xFF68756E), fontSize: 13)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Обновить проект',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ]),
          ),
          const TabBar(tabs: [
            Tab(text: 'Задачи'),
            Tab(text: 'Участники'),
          ]),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? _LoadError(message: _error!, onRetry: _load)
                    : TabBarView(children: [
                        _buildTaskTab(),
                        _buildMembersTab(),
                      ]),
          ),
        ],
      );

  Widget _buildTaskTab() => DefaultTabController(
        length: 2,
        child: Column(children: [
          if (_canCreate)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
              child: Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  key: const Key('add-task'),
                  onPressed: _createTask,
                  icon: const Icon(Icons.add_task),
                  label: const Text('Новая задача'),
                ),
              ),
            ),
          const TabBar(tabs: [
            Tab(icon: Icon(Icons.call_received), text: 'Мне поручили'),
            Tab(icon: Icon(Icons.call_made), text: 'Я выдал'),
          ]),
          Expanded(
            child: TabBarView(children: [
              _taskList(_tasks.where((task) => task.assignedToMe).toList(),
                  issuedByMe: false),
              _taskList(_tasks.where((task) => task.issuedByMe).toList(),
                  issuedByMe: true),
            ]),
          ),
        ]),
      );

  Widget _taskList(List<WorkTask> tasks, {required bool issuedByMe}) =>
      tasks.isEmpty
          ? _ProjectEmptyState(
              icon: issuedByMe ? Icons.call_made : Icons.call_received,
              title: issuedByMe
                  ? 'Вы ещё не выдавали задачи'
                  : 'Вам пока не выдали задач',
              message: issuedByMe
                  ? 'Создайте задачу и назначьте её участнику проекта.'
                  : 'Назначенные вам задачи появятся здесь.',
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                itemCount: tasks.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final task = tasks[index];
                  return _TaskCard(
                    task: task,
                    canEdit: _canEdit,
                    canDelete: _canDelete,
                    onEdit: () => _editTask(task),
                    onDelete: () => _deleteTask(task),
                    onChat: () => _openChat(task),
                    onPublish: () => _publishTask(task),
                    onReview: (approve) => _reviewTask(task, approve: approve),
                  );
                },
              ),
            );

  Widget _buildMembersTab() => Column(children: [
        if (_isAdmin)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                key: const Key('add-project-member'),
                onPressed: _addMember,
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Добавить участника'),
              ),
            ),
          ),
        Expanded(
          child: _members.isEmpty
              ? const _ProjectEmptyState(
                  icon: Icons.group_outlined,
                  title: 'Нет участников проекта',
                  message: 'Администратор группы может добавить участников.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  itemCount: _members.length,
                  separatorBuilder: (context, index) =>
                      const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final member = _members[index];
                    return ListTile(
                      leading: _PersonAvatar(name: member.name),
                      title: Text(member.name,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(member.userId),
                      trailing: _isAdmin &&
                              member.userId != widget.currentUser.userId
                          ? IconButton(
                              tooltip: 'Убрать из проекта',
                              onPressed: () => _removeMember(member),
                              icon: const Icon(Icons.person_remove_outlined),
                            )
                          : null,
                    );
                  },
                ),
        ),
      ]);

  Future<void> _createTask() async {
    final result = await showDialog<_TaskFormResult>(
      context: context,
      builder: (context) => _TaskEditorDialog(members: _members),
    );
    if (result == null) return;
    try {
      await widget.api.createTask(
        widget.project.id,
        title: result.title,
        description: result.description,
        status: 'todo',
        deadline: result.deadline,
        assigneeId: result.assigneeId,
      );
      await _load();
    } on ApiException catch (error) {
      _message(error.message);
    }
  }

  Future<void> _editTask(WorkTask task) async {
    final result = await showDialog<_TaskFormResult>(
      context: context,
      builder: (context) => _TaskEditorDialog(task: task, members: _members),
    );
    if (result == null) return;
    try {
      await widget.api.updateTask(
        task.id,
        title: result.title,
        description: result.description,
        deadline: result.deadline,
        assigneeId: result.assigneeId,
      );
      await _load();
    } on ApiException catch (error) {
      _message(error.message);
    }
  }

  Future<void> _deleteTask(WorkTask task) async {
    final confirmed = await _confirm(
      context,
      'Удалить задачу?',
      '«${task.title}» будет удалена из проекта.',
    );
    if (!confirmed) return;
    try {
      await widget.api.deleteTask(task.id);
      await _load();
    } on ApiException catch (error) {
      _message(error.message);
    }
  }

  Future<void> _publishTask(WorkTask task) async {
    final confirmed = await _confirm(
      context,
      'Отправить на проверку?',
      'Автор задачи получит уведомление и сможет принять результат или вернуть задачу в работу.',
    );
    if (!confirmed) return;
    try {
      await widget.api.publishTask(task.id);
      await _load();
    } on ApiException catch (error) {
      _message(error.message);
    }
  }

  Future<void> _reviewTask(WorkTask task, {required bool approve}) async {
    try {
      await widget.api.reviewTask(task.id, approve: approve);
      await _load();
    } on ApiException catch (error) {
      _message(error.message);
    }
  }

  Future<void> _openChat(WorkTask task) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (context) => TaskChatSheet(
          api: widget.api,
          task: task,
          currentUser: widget.currentUser,
        ),
      );

  Future<void> _addMember() async {
    final existing = _members.map((member) => member.userId).toSet();
    final available = widget.groupMembers
        .where((member) => !existing.contains(member.userId))
        .toList();
    if (available.isEmpty) {
      _message('Все участники группы уже добавлены в проект');
      return;
    }
    final selectedId = await showDialog<String>(
      context: context,
      builder: (context) => _SelectMemberDialog(members: available),
    );
    if (selectedId == null) return;
    try {
      await widget.api.addProjectMember(widget.project.id, selectedId);
      await _load();
    } on ApiException catch (error) {
      _message(error.message);
    }
  }

  Future<void> _removeMember(ProjectMember member) async {
    final confirmed = await _confirm(
      context,
      'Убрать участника из проекта?',
      member.name,
    );
    if (!confirmed) return;
    try {
      await widget.api.removeProjectMember(widget.project.id, member.userId);
      await _load();
    } on ApiException catch (error) {
      _message(error.message);
    }
  }

  void _message(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({
    required this.task,
    required this.canEdit,
    required this.canDelete,
    required this.onEdit,
    required this.onDelete,
    required this.onChat,
    required this.onPublish,
    required this.onReview,
  });

  final WorkTask task;
  final bool canEdit;
  final bool canDelete;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onChat;
  final VoidCallback onPublish;
  final ValueChanged<bool> onReview;

  @override
  Widget build(BuildContext context) {
    final status = _statusLabel(task.status);
    final indicator = _taskIndicator(task);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFDCE4DC)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: status.$2,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(status.$1,
                  style: TextStyle(
                      color: status.$3,
                      fontSize: 12,
                      fontWeight: FontWeight.w700)),
            ),
            const Spacer(),
            if (task.issuedByMe && task.status == 'review') ...[
              IconButton(
                tooltip: 'Вернуть задачу в работу',
                onPressed: () => onReview(false),
                icon: const Icon(Icons.undo, color: Color(0xFF8A4B18)),
              ),
              IconButton(
                tooltip: 'Принять и закрыть задачу',
                onPressed: () => onReview(true),
                icon: const Icon(Icons.check_circle_outline,
                    color: Color(0xFF24543F)),
              ),
            ],
            IconButton(
              key: Key('task-chat-${task.id}'),
              tooltip: 'Открыть чат задачи',
              onPressed: onChat,
              icon: const Icon(Icons.chat_bubble_outline),
            ),
            if (canEdit || canDelete)
              PopupMenuButton<String>(
                tooltip: 'Действия с задачей',
                onSelected: (action) {
                  if (action == 'edit') onEdit();
                  if (action == 'delete') onDelete();
                },
                itemBuilder: (context) => [
                  if (canEdit)
                    const PopupMenuItem(value: 'edit', child: Text('Изменить')),
                  if (canDelete)
                    const PopupMenuItem(
                        value: 'delete', child: Text('Удалить')),
                ],
              ),
            if (indicator != null) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: indicator.$1,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                      color: indicator.$2, shape: BoxShape.circle),
                  child: Icon(indicator.$3, size: 17, color: indicator.$4),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 11),
          Text(task.title,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          if (task.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(task.description,
                style: const TextStyle(color: Color(0xFF68756E))),
          ],
          if (task.deadline != null) ...[
            const SizedBox(height: 10),
            Row(children: [
              Icon(Icons.event_outlined,
                  size: 16,
                  color: task.isOverdue
                      ? const Color(0xFFB63D37)
                      : const Color(0xFF68756E)),
              const SizedBox(width: 6),
              Text(
                '${task.isOverdue ? 'Просрочено · ' : 'Срок · '}${_formatDate(task.deadline!)}',
                style: TextStyle(
                  color: task.isOverdue
                      ? const Color(0xFFB63D37)
                      : const Color(0xFF68756E),
                  fontSize: 13,
                  fontWeight: task.isOverdue ? FontWeight.w700 : null,
                ),
              ),
            ]),
          ],
          const SizedBox(height: 14),
          Row(children: [
            const Icon(Icons.person_outline,
                size: 17, color: Color(0xFF68756E)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                task.assignedToMe
                    ? 'Выдана: ${task.createdByName}'
                    : 'Исполнитель: ${task.assigneeName ?? 'не назначен'}',
                style: const TextStyle(color: Color(0xFF68756E), fontSize: 13),
              ),
            ),
            Text('#${task.id}',
                style: const TextStyle(color: Color(0xFF909A93), fontSize: 12)),
          ]),
          if (task.assignedToMe &&
              task.status != 'review' &&
              task.status != 'done') ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                key: Key('publish-task-${task.id}'),
                onPressed: onPublish,
                icon: const Icon(Icons.publish_outlined),
                label: const Text('Опубликовать'),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  (String, Color, Color) _statusLabel(String status) => switch (status) {
        'review' => (
            'На проверке',
            const Color(0xFFFFE9CF),
            const Color(0xFF8A4B18)
          ),
        'in_progress' => (
            'В работе',
            const Color(0xFFFFE9CF),
            const Color(0xFF8A4B18)
          ),
        'done' => ('Готово', const Color(0xFFE0F0E4), const Color(0xFF24543F)),
        _ => ('К выполнению', const Color(0xFFE8ECE8), const Color(0xFF4F5C55)),
      };

  (String, Color, IconData, Color)? _taskIndicator(WorkTask task) {
    if (task.isOverdue) {
      return (
        'Дедлайн прошёл',
        const Color(0xFFFFE2DE),
        Icons.close_rounded,
        const Color(0xFFB63D37),
      );
    }
    if (task.status == 'review') {
      return (
        'Ожидает проверки',
        const Color(0xFFFFE9CF),
        Icons.autorenew_rounded,
        const Color(0xFF8A4B18),
      );
    }
    if (task.status == 'done') {
      return (
        'Задача закрыта',
        const Color(0xFFE0F0E4),
        Icons.check_rounded,
        const Color(0xFF24543F),
      );
    }
    return null;
  }
}

class _TaskEditorDialog extends StatefulWidget {
  const _TaskEditorDialog({required this.members, this.task});

  final List<ProjectMember> members;
  final WorkTask? task;

  @override
  State<_TaskEditorDialog> createState() => _TaskEditorDialogState();
}

class _TaskEditorDialogState extends State<_TaskEditorDialog> {
  late final _title = TextEditingController(text: widget.task?.title ?? '');
  late final _description =
      TextEditingController(text: widget.task?.description ?? '');
  late String _assigneeId = widget.task?.assigneeId ?? '';
  DateTime? _deadline;

  @override
  void initState() {
    super.initState();
    _deadline = widget.task?.deadline;
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.task == null ? 'Новая задача' : 'Изменить задачу'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                key: const Key('task-title'),
                controller: _title,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Название'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Описание'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('task-deadline'),
                onPressed: _chooseDeadline,
                icon: const Icon(Icons.event_outlined),
                label: Text(_deadline == null
                    ? 'Добавить дедлайн'
                    : 'Дедлайн · ${_formatDate(_deadline!)}'),
              ),
              if (_deadline != null)
                TextButton.icon(
                  onPressed: () => setState(() => _deadline = null),
                  icon: const Icon(Icons.close, size: 16),
                  label: const Text('Убрать дедлайн'),
                ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _assigneeId,
                decoration: const InputDecoration(labelText: 'Исполнитель'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Не назначен')),
                  for (final member in widget.members)
                    DropdownMenuItem(
                        value: member.userId, child: Text(member.name)),
                ],
                onChanged: (value) => setState(() => _assigneeId = value ?? ''),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена')),
          FilledButton(
            key: const Key('save-task'),
            onPressed: _save,
            child: const Text('Сохранить'),
          ),
        ],
      );

  void _save() {
    final title = _title.text.trim();
    if (title.length < 2) return;
    Navigator.pop(
      context,
      _TaskFormResult(
        title: title,
        description: _description.text.trim(),
        deadline: _deadline,
        assigneeId: _assigneeId.isEmpty ? null : _assigneeId,
      ),
    );
  }

  Future<void> _chooseDeadline() async {
    final today = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: _deadline ?? today,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 10),
    );
    if (selected != null) setState(() => _deadline = selected);
  }
}

class _TaskFormResult {
  const _TaskFormResult({
    required this.title,
    required this.description,
    required this.deadline,
    required this.assigneeId,
  });

  final String title;
  final String description;
  final DateTime? deadline;
  final String? assigneeId;
}

String _formatDate(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}.${value.month.toString().padLeft(2, '0')}.${value.year}';

class _SelectMemberDialog extends StatefulWidget {
  const _SelectMemberDialog({required this.members});
  final List<GroupMember> members;

  @override
  State<_SelectMemberDialog> createState() => _SelectMemberDialogState();
}

class _SelectMemberDialogState extends State<_SelectMemberDialog> {
  String? _selected;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Добавить в проект'),
        content: DropdownButtonFormField<String>(
          initialValue: _selected,
          decoration: const InputDecoration(labelText: 'Участник группы'),
          items: [
            for (final member in widget.members)
              DropdownMenuItem(value: member.userId, child: Text(member.name)),
          ],
          onChanged: (value) => setState(() => _selected = value),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена')),
          FilledButton(
            onPressed: _selected == null
                ? null
                : () => Navigator.pop(context, _selected),
            child: const Text('Добавить'),
          ),
        ],
      );
}

class _ProjectEmptyState extends StatelessWidget {
  const _ProjectEmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 38, color: const Color(0xFF65816E)),
            const SizedBox(height: 14),
            Text(title,
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF68756E))),
          ]),
        ),
      );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Повторить')),
        ]),
      );
}

class _PersonAvatar extends StatelessWidget {
  const _PersonAvatar({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) => CircleAvatar(
        backgroundColor: const Color(0xFFD7E8D8),
        child: Text(_initials(name),
            style: const TextStyle(
                color: Color(0xFF24543F), fontWeight: FontWeight.w700)),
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

Future<bool> _confirm(
        BuildContext context, String title, String message) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Подтвердить')),
        ],
      ),
    ) ??
    false;
