import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/workspace_models.dart';
import '../services/api_service.dart';
import 'auth_screen.dart';
import 'group_chat_screen.dart';
import 'member_profile_screen.dart';
import 'project_screen.dart';
import '../widgets/russian_phone_formatter.dart';

enum _WorkspaceSection { groups, inbox, profile }

class WorkspaceHomeScreen extends StatefulWidget {
  const WorkspaceHomeScreen({super.key});

  @override
  State<WorkspaceHomeScreen> createState() => _WorkspaceHomeScreenState();
}

class _WorkspaceHomeScreenState extends State<WorkspaceHomeScreen> {
  final _api = ApiService();
  AppUser? _user;
  _WorkspaceSection _section = _WorkspaceSection.groups;
  WorkGroup? _selectedGroup;
  List<WorkGroup> _groups = [];
  List<GroupInvitation> _invitations = [];
  List<NotificationItem> _notifications = [];
  int _unreadNotifications = 0;
  bool _loading = false;
  String? _error;
  Timer? _notificationTimer;

  @override
  void initState() {
    super.initState();
    _notificationTimer = Timer.periodic(
        const Duration(seconds: 15), (_) => _refreshNotificationFeed());
  }

  @override
  void dispose() {
    _notificationTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    if (user == null) {
      return AuthScreen(api: _api, onAuthenticated: _onAuthenticated);
    }
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 820;
      return Scaffold(
        body: SafeArea(
          child: Row(children: [
            if (wide) _sideNavigation(user),
            Expanded(child: _mainContent(user)),
          ]),
        ),
        bottomNavigationBar: wide ? null : _bottomNavigation(),
      );
    });
  }

  Future<void> _onAuthenticated(AuthResult result) async {
    setState(() {
      _user = result.user;
      _section = _WorkspaceSection.groups;
    });
    await _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final groups = await _api.groups();
      final invitations = await _api.invitations();
      final notificationFeed = await _api.notifications();
      if (!mounted) return;
      setState(() {
        _groups = groups;
        _invitations = invitations;
        _notifications = notificationFeed.items;
        _unreadNotifications = notificationFeed.unreadCount;
        if (_selectedGroup != null) {
          _selectedGroup = groups.cast<WorkGroup?>().firstWhere(
                (group) => group?.id == _selectedGroup!.id,
                orElse: () => null,
              );
        }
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
          _error =
              'Не удалось загрузить данные. Проверьте соединение с сервером.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _refreshNotificationFeed() async {
    if (_user == null) return;
    try {
      final feed = await _api.notifications();
      if (!mounted) return;
      setState(() {
        _notifications = feed.items;
        _unreadNotifications = feed.unreadCount;
      });
    } on ApiException {
      // The next polling cycle will retry without interrupting the current screen.
    }
  }

  Widget _mainContent(AppUser user) {
    final group = _selectedGroup;
    final title = group?.name ??
        switch (_section) {
          _WorkspaceSection.groups => 'Рабочие группы',
          _WorkspaceSection.inbox => 'Уведомления',
          _WorkspaceSection.profile => 'Профиль',
        };
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 18, 12),
        child: Row(children: [
          if (group != null)
            IconButton(
              tooltip: 'К списку групп',
              onPressed: () => setState(() => _selectedGroup = null),
              icon: const Icon(Icons.arrow_back),
            ),
          Expanded(
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ),
          if (group == null && _section == _WorkspaceSection.groups)
            FilledButton.tonalIcon(
              key: const Key('create-group'),
              onPressed: _createGroup,
              icon: const Icon(Icons.add),
              label: const Text('Группа'),
            ),
          if (group == null && _section != _WorkspaceSection.inbox)
            IconButton(
              tooltip: 'Открыть уведомления',
              onPressed: () =>
                  setState(() => _section = _WorkspaceSection.inbox),
              icon: _NotificationBadge(count: _incomingCount(user)),
            ),
          if (group == null) ...[
            const SizedBox(width: 4),
            _Avatar(name: user.name),
          ],
        ]),
      ),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? _ErrorState(message: _error!, onRetry: _reload)
                : group != null
                    ? GroupDetailScreen(
                        key: ValueKey(group.id),
                        api: _api,
                        group: group,
                        user: user,
                        onChanged: _reload,
                      )
                    : switch (_section) {
                        _WorkspaceSection.groups => _GroupsScreen(
                            groups: _groups,
                            onOpen: (item) =>
                                setState(() => _selectedGroup = item),
                            onCreate: _createGroup,
                          ),
                        _WorkspaceSection.inbox => _InboxScreen(
                            user: user,
                            invitations: _invitations,
                            notifications: _notifications,
                            api: _api,
                            onChanged: _reload,
                          ),
                        _WorkspaceSection.profile => _ProfileScreen(
                            user: user,
                            api: _api,
                            onUserUpdated: (updated) =>
                                setState(() => _user = updated),
                            onSignOut: _signOut,
                          ),
                      },
      ),
    ]);
  }

  int _incomingCount(AppUser user) =>
      _unreadNotifications +
      _invitations
          .where((invite) =>
              invite.isIncomingFor(user.userId) && invite.status == 'pending')
          .length;

  Widget _bottomNavigation() => NavigationBar(
        selectedIndex: _section.index,
        onDestinationSelected: (index) => setState(() {
          _selectedGroup = null;
          _section = _WorkspaceSection.values[index];
        }),
        destinations: [
          const NavigationDestination(
              icon: Icon(Icons.groups_outlined),
              selectedIcon: Icon(Icons.groups),
              label: 'Группы'),
          NavigationDestination(
              icon: _NotificationBadge(
                  count: _user == null ? 0 : _incomingCount(_user!)),
              selectedIcon: _NotificationBadge(
                  count: _user == null ? 0 : _incomingCount(_user!),
                  selected: true),
              label: 'Входящие'),
          const NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Профиль'),
        ],
      );

  Widget _sideNavigation(AppUser user) => Container(
        width: 256,
        decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(right: BorderSide(color: Color(0xFFDCE4DC)))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 24, 16, 24),
            child: Row(children: [
              const _BrandMark(),
              const SizedBox(width: 11),
              Text('Смена',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
            ]),
          ),
          Expanded(
            child: NavigationRail(
              extended: true,
              selectedIndex: _section.index,
              onDestinationSelected: (index) => setState(() {
                _selectedGroup = null;
                _section = _WorkspaceSection.values[index];
              }),
              destinations: [
                const NavigationRailDestination(
                    icon: Icon(Icons.groups_outlined),
                    selectedIcon: Icon(Icons.groups),
                    label: Text('Группы')),
                NavigationRailDestination(
                    icon: _NotificationBadge(count: _incomingCount(user)),
                    selectedIcon: _NotificationBadge(
                        count: _incomingCount(user), selected: true),
                    label: const Text('Входящие')),
                const NavigationRailDestination(
                    icon: Icon(Icons.person_outline),
                    selectedIcon: Icon(Icons.person),
                    label: Text('Профиль')),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(children: [
              _Avatar(name: user.name),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(user.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
          ),
        ]),
      );

  Future<void> _createGroup() async {
    final name = await _showTextDialog(
        context, 'Новая рабочая группа', 'Название группы', 'Создать');
    if (name == null || name.trim().length < 2) return;
    try {
      await _api.createGroup(name.trim());
      await _reload();
    } on ApiException catch (error) {
      _message(error.message);
    }
  }

  void _signOut() {
    _api.setToken(null);
    setState(() {
      _user = null;
      _groups = [];
      _invitations = [];
      _notifications = [];
      _unreadNotifications = 0;
      _selectedGroup = null;
      _section = _WorkspaceSection.groups;
    });
  }

  void _message(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

class GroupDetailScreen extends StatefulWidget {
  const GroupDetailScreen({
    super.key,
    required this.api,
    required this.group,
    required this.user,
    required this.onChanged,
  });

  final ApiService api;
  final WorkGroup group;
  final AppUser user;
  final Future<void> Function() onChanged;

  @override
  State<GroupDetailScreen> createState() => _GroupDetailScreenState();
}

class _GroupDetailScreenState extends State<GroupDetailScreen> {
  List<GroupMember> _members = [];
  List<GroupRole> _roles = [];
  List<ProjectSummary> _projects = [];
  GroupMember? _myMembership;
  ProjectSummary? _openedProject;
  bool _loading = true;
  String? _error;

  bool get _isAdmin => _myMembership?.isAdmin ?? widget.group.isAdmin;
  bool get _canInvite =>
      _isAdmin ||
      (_myMembership?.permissions.contains('group.invite') ?? false);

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
      final result = await Future.wait([
        widget.api.groupMembers(widget.group.id),
        widget.api.roles(widget.group.id),
        widget.api.projects(widget.group.id),
      ]);
      final members = result[0] as List<GroupMember>;
      final roles = result[1] as List<GroupRole>;
      final projects = result[2] as List<ProjectSummary>;
      if (!mounted) return;
      setState(() {
        _members = members;
        _roles = roles;
        _projects = projects;
        _myMembership = members.cast<GroupMember?>().firstWhere(
              (member) => member?.userId == widget.user.userId,
              orElse: () => null,
            );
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
          _error = 'Не удалось загрузить рабочую группу';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return _ErrorState(message: _error!, onRetry: _load);
    final project = _openedProject;
    final myMembership = _myMembership;
    if (project != null && myMembership != null) {
      return DefaultTabController(
        key: ValueKey('project-tabs-${project.id}'),
        length: 2,
        animationDuration: Duration.zero,
        child: ProjectScreen(
          api: widget.api,
          project: project,
          group: widget.group,
          currentUser: widget.user,
          groupMembers: _members,
          myMembership: myMembership,
          onBack: () => setState(() => _openedProject = null),
        ),
      );
    }
    return _groupTabs();
  }

  Widget _groupTabs() => DefaultTabController(
        key: ValueKey('group-tabs-${widget.group.id}'),
        length: 4,
        animationDuration: Duration.zero,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(children: [
              Text('ID группы ${widget.group.id}',
                  style:
                      const TextStyle(color: Color(0xFF68756E), fontSize: 13)),
              const Spacer(),
              if (_canInvite)
                FilledButton.tonalIcon(
                  key: const Key('invite-group-member'),
                  onPressed: _inviteMember,
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Пригласить'),
                ),
            ]),
          ),
          const TabBar(isScrollable: true, tabs: [
            Tab(text: 'Участники'),
            Tab(text: 'Проекты'),
            Tab(text: 'Роли'),
            Tab(text: 'Чат'),
          ]),
          Expanded(
            child: TabBarView(children: [
              _membersTab(),
              _projectsTab(),
              _rolesTab(),
              GroupChatScreen(
                api: widget.api,
                group: widget.group,
                currentUser: widget.user,
                members: _members,
              ),
            ]),
          ),
        ]),
      );

  Widget _membersTab() => _members.isEmpty
      ? const _EmptyState(
          icon: Icons.groups_outlined,
          title: 'В группе пока нет участников',
          message: 'Пригласите коллегу по его ID пользователя.')
      : ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
          itemCount: _members.length,
          separatorBuilder: (context, index) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final member = _members[index];
            return ListTile(
              key: Key('member-profile-${member.userId}'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => MemberProfileScreen(
                    api: widget.api,
                    member: member,
                  ),
                ),
              ),
              leading: _Avatar(name: member.name),
              title: Text(member.name,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(member.role?.name ??
                  (member.isAdmin ? 'Администратор' : member.userId)),
              trailing: _isAdmin && !member.isAdmin
                  ? PopupMenuButton<String>(
                      tooltip: 'Управление участником',
                      onSelected: (value) {
                        if (value == 'role') _assignRole(member);
                        if (value == 'remove') _removeMember(member);
                      },
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                            value: 'role', child: Text('Назначить роль')),
                        PopupMenuItem(
                            value: 'remove', child: Text('Удалить из группы')),
                      ],
                    )
                  : Text(member.isAdmin ? 'Администратор' : member.userId,
                      style: const TextStyle(
                          color: Color(0xFF68756E), fontSize: 12)),
            );
          },
        );

  Widget _projectsTab() => Column(children: [
        if (_isAdmin)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
            child: Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                key: const Key('create-project'),
                onPressed: _createProject,
                icon: const Icon(Icons.add),
                label: const Text('Новый проект'),
              ),
            ),
          ),
        Expanded(
          child: _projects.isEmpty
              ? const _EmptyState(
                  icon: Icons.folder_open_outlined,
                  title: 'В группе пока нет проектов',
                  message: 'Администратор может создать первый проект.')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  itemCount: _projects.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 9),
                  itemBuilder: (context, index) {
                    final project = _projects[index];
                    return _ProjectTile(
                      project: project,
                      onTap: project.isMember
                          ? () => setState(() => _openedProject = project)
                          : null,
                    );
                  },
                ),
        ),
      ]);

  Widget _rolesTab() => Column(children: [
        if (_isAdmin)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
            child: Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                key: const Key('create-role'),
                onPressed: () => _editRole(),
                icon: const Icon(Icons.add),
                label: const Text('Создать роль'),
              ),
            ),
          ),
        Expanded(
          child: _roles.isEmpty
              ? _EmptyState(
                  icon: Icons.admin_panel_settings_outlined,
                  title: 'Пользовательские роли не созданы',
                  message: _isAdmin
                      ? 'Создайте роль и выберите разрешённые действия с задачами.'
                      : 'Администратор группы может создать роли.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  itemCount: _roles.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 9),
                  itemBuilder: (context, index) {
                    final role = _roles[index];
                    return _RoleTile(
                      role: role,
                      canManage: _isAdmin,
                      onEdit: () => _editRole(role),
                      onDelete: () => _deleteRole(role),
                    );
                  },
                ),
        ),
      ]);

  Future<void> _inviteMember() async {
    final userId = await showDialog<String>(
      context: context,
      builder: (context) => const _UserIdDialog(),
    );
    if (userId == null) return;
    try {
      await widget.api.inviteToGroup(widget.group.id, userId.trim());
      _showMessage('Приглашение отправлено');
      await widget.onChanged();
    } on ApiException catch (error) {
      _showMessage(error.message);
    }
  }

  Future<void> _removeMember(GroupMember member) async {
    final ok = await _confirmDialog('Удалить участника?',
        '${member.name} потеряет доступ к группе и проектам.');
    if (!ok) return;
    try {
      await widget.api.removeGroupMember(widget.group.id, member.userId);
      await _load();
    } on ApiException catch (error) {
      _showMessage(error.message);
    }
  }

  Future<void> _assignRole(GroupMember member) async {
    final selected = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Роль для ${member.name}'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, -1),
            child: const Text('Без роли'),
          ),
          for (final role in _roles)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, role.id),
              child: Text(role.name),
            ),
        ],
      ),
    );
    if (selected == null) return;
    try {
      await widget.api.assignRole(
          widget.group.id, member.userId, selected < 0 ? null : selected);
      await _load();
    } on ApiException catch (error) {
      _showMessage(error.message);
    }
  }

  Future<void> _editRole([GroupRole? role]) async {
    final result = await showDialog<_RoleFormResult>(
      context: context,
      builder: (context) => _RoleEditorDialog(role: role),
    );
    if (result == null) return;
    try {
      if (role == null) {
        await widget.api
            .createRole(widget.group.id, result.name, result.permissions);
      } else {
        await widget.api.updateRole(
            widget.group.id, role.id, result.name, result.permissions);
      }
      await _load();
    } on ApiException catch (error) {
      _showMessage(error.message);
    }
  }

  Future<void> _deleteRole(GroupRole role) async {
    final ok = await _confirmDialog(
        'Удалить роль?', 'У участников с этой ролью права будут сняты.');
    if (!ok) return;
    try {
      await widget.api.deleteRole(widget.group.id, role.id);
      await _load();
    } on ApiException catch (error) {
      _showMessage(error.message);
    }
  }

  Future<void> _createProject() async {
    final result = await showDialog<_ProjectFormResult>(
      context: context,
      builder: (context) => const _ProjectEditorDialog(),
    );
    if (result == null) return;
    try {
      await widget.api
          .createProject(widget.group.id, result.name, result.description);
      await _load();
    } on ApiException catch (error) {
      _showMessage(error.message);
    }
  }

  Future<bool> _confirmDialog(String title, String message) async =>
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

  void _showMessage(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

class _GroupsScreen extends StatelessWidget {
  const _GroupsScreen(
      {required this.groups, required this.onOpen, required this.onCreate});
  final List<WorkGroup> groups;
  final ValueChanged<WorkGroup> onOpen;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) => _PageWidth(
        child: groups.isEmpty
            ? _EmptyState(
                icon: Icons.groups_outlined,
                title: 'Пока нет рабочих групп',
                message: 'Создайте группу или примите приглашение.',
                action: 'Создать группу',
                onAction: onCreate)
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                itemCount: groups.length,
                separatorBuilder: (context, index) => const SizedBox(height: 9),
                itemBuilder: (context, index) => _GroupTile(
                    group: groups[index], onTap: () => onOpen(groups[index])),
              ),
      );
}

class _InboxScreen extends StatelessWidget {
  const _InboxScreen({
    required this.user,
    required this.invitations,
    required this.notifications,
    required this.api,
    required this.onChanged,
  });

  final AppUser user;
  final List<GroupInvitation> invitations;
  final List<NotificationItem> notifications;
  final ApiService api;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final pending = invitations.where((item) => item.status == 'pending');
    final incoming =
        pending.where((item) => item.isIncomingFor(user.userId)).toList();
    final outgoing =
        pending.where((item) => !item.isIncomingFor(user.userId)).toList();
    return _PageWidth(
      child: DefaultTabController(
        length: 3,
        child: Column(children: [
          const TabBar(isScrollable: true, tabs: [
            Tab(text: 'Уведомления'),
            Tab(text: 'Входящие'),
            Tab(text: 'Отправленные'),
          ]),
          Expanded(
            child: TabBarView(children: [
              _NotificationList(
                  items: notifications, api: api, onChanged: onChanged),
              _InvitationList(
                  items: incoming,
                  incoming: true,
                  api: api,
                  onChanged: onChanged),
              _InvitationList(
                  items: outgoing,
                  incoming: false,
                  api: api,
                  onChanged: onChanged),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _NotificationList extends StatelessWidget {
  const _NotificationList({
    required this.items,
    required this.api,
    required this.onChanged,
  });

  final List<NotificationItem> items;
  final ApiService api;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) => items.isEmpty
      ? const _EmptyState(
          icon: Icons.notifications_none,
          title: 'Уведомлений пока нет',
          message: 'Изменения ролей и проектов появятся здесь.')
      : ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: items.length,
          separatorBuilder: (context, index) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final item = items[index];
            return Material(
              color: item.isRead ? Colors.white : const Color(0xFFEAF2EB),
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: item.isRead
                    ? null
                    : () async {
                        try {
                          await api.markNotificationRead(item.id);
                          await onChanged();
                        } on ApiException catch (error) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(error.message)));
                        }
                      },
                child: Container(
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFFDCE4DC)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(children: [
                    Icon(_notificationIcon(item.type),
                        color: const Color(0xFF24543F)),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.title,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text(item.body,
                              style: const TextStyle(
                                  color: Color(0xFF68756E), fontSize: 13)),
                        ],
                      ),
                    ),
                    if (!item.isRead)
                      const Padding(
                        padding: EdgeInsets.only(left: 8),
                        child: Icon(Icons.circle,
                            size: 9, color: Color(0xFFC85B45)),
                      )
                    else
                      IconButton(
                        key: Key('delete-notification-${item.id}'),
                        tooltip: 'Удалить уведомление',
                        onPressed: () => _delete(context, item),
                        icon: const Icon(Icons.close, size: 19),
                      ),
                  ]),
                ),
              ),
            );
          },
        );

  Future<void> _delete(BuildContext context, NotificationItem item) async {
    try {
      await api.deleteNotification(item.id);
      await onChanged();
    } on ApiException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

IconData _notificationIcon(String type) => switch (type) {
      'role_changed' => Icons.badge_outlined,
      'project_added' => Icons.folder_open_outlined,
      'task_assigned' => Icons.assignment_ind_outlined,
      'task_review_requested' => Icons.rate_review_outlined,
      'task_review_approved' => Icons.task_alt,
      'task_review_returned' => Icons.assignment_return_outlined,
      'task_message' => Icons.chat_bubble_outline,
      'group_mention' => Icons.alternate_email,
      _ => Icons.notifications_outlined,
    };

class _InvitationList extends StatelessWidget {
  const _InvitationList({
    required this.items,
    required this.incoming,
    required this.api,
    required this.onChanged,
  });

  final List<GroupInvitation> items;
  final bool incoming;
  final ApiService api;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) => items.isEmpty
      ? _EmptyState(
          icon: incoming ? Icons.notifications_none : Icons.send_outlined,
          title: incoming ? 'Новых приглашений нет' : 'Нет ожидающих ответов',
          message: incoming
              ? 'Приглашения в группы появятся здесь.'
              : 'Отправленные вами приглашения появятся здесь.')
      : ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: items.length,
          separatorBuilder: (context, index) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final invitation = items[index];
            return Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: const Color(0xFFDCE4DC)),
                  borderRadius: BorderRadius.circular(8)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(invitation.groupName,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 5),
                    Text(
                        incoming
                            ? 'От ${invitation.senderName} · ${invitation.senderId}'
                            : 'Для ${invitation.recipientName} · ${invitation.recipientId}',
                        style: const TextStyle(
                            color: Color(0xFF68756E), fontSize: 13)),
                    if (incoming) ...[
                      const SizedBox(height: 14),
                      Wrap(spacing: 8, children: [
                        OutlinedButton(
                          onPressed: () => _respond(
                              context, invitation, api, onChanged, false),
                          child: const Text('Отклонить'),
                        ),
                        FilledButton(
                          onPressed: () => _respond(
                              context, invitation, api, onChanged, true),
                          child: const Text('Принять'),
                        ),
                      ]),
                    ],
                  ]),
            );
          },
        );

  Future<void> _respond(BuildContext context, GroupInvitation invitation,
      ApiService api, Future<void> Function() onChanged, bool accept) async {
    try {
      await api.respondToInvitation(invitation.id, accept: accept);
      await onChanged();
    } on ApiException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

class _ProfileScreen extends StatelessWidget {
  const _ProfileScreen({
    required this.user,
    required this.api,
    required this.onUserUpdated,
    required this.onSignOut,
  });
  final AppUser user;
  final ApiService api;
  final ValueChanged<AppUser> onUserUpdated;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) => _PageWidth(
        child: ListView(padding: const EdgeInsets.all(20), children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: const Color(0xFFDCE4DC)),
                borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              _Avatar(name: user.name, size: 54),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(user.name,
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(user.email,
                          style: const TextStyle(color: Color(0xFF68756E))),
                    ]),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          _InfoRow(label: 'ID пользователя', value: user.userId),
          if (user.workEmails.isNotEmpty)
            _InfoRow(label: 'Рабочие почты', value: user.workEmails.join('\n')),
          if (user.phone != null && user.phone!.isNotEmpty)
            _InfoRow(label: 'Телефон', value: user.phone!),
          if (user.position != null && user.position!.isNotEmpty)
            _InfoRow(label: 'Должность', value: user.position!),
          if (user.department != null && user.department!.isNotEmpty)
            _InfoRow(label: 'Отдел', value: user.department!),
          const SizedBox(height: 20),
          FilledButton.tonalIcon(
            key: const Key('edit-profile'),
            onPressed: () => _editProfile(context),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Изменить профиль'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('change-password'),
            onPressed: () => _changePassword(context),
            icon: const Icon(Icons.lock_reset),
            label: const Text('Сменить пароль'),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
              onPressed: onSignOut,
              icon: const Icon(Icons.logout),
              label: const Text('Выйти из аккаунта')),
        ]),
      );

  Future<void> _editProfile(BuildContext context) async {
    final result = await showDialog<_ProfileEditResult>(
      context: context,
      builder: (context) => _ProfileEditorDialog(user: user),
    );
    if (result == null) return;
    try {
      onUserUpdated(await api.updateProfile(
        name: result.name,
        email: result.email,
        workEmails: result.workEmails,
        phone: result.phone,
        position: result.position,
        department: result.department,
      ));
    } on ApiException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _changePassword(BuildContext context) async {
    final values = await showDialog<_PasswordChangeResult>(
      context: context,
      builder: (context) => const _PasswordEditorDialog(),
    );
    if (values == null) return;
    try {
      await api.changePassword(
          oldPassword: values.oldPassword, newPassword: values.newPassword);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Пароль успешно изменён')));
    } on ApiException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

class _ProfileEditorDialog extends StatefulWidget {
  const _ProfileEditorDialog({required this.user});
  final AppUser user;

  @override
  State<_ProfileEditorDialog> createState() => _ProfileEditorDialogState();
}

class _ProfileEditorDialogState extends State<_ProfileEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.user.name);
  late final _email = TextEditingController(text: widget.user.email);
  late final _workEmails = TextEditingController(
    text: widget.user.workEmails.join('\n'),
  );
  late final _phone = TextEditingController(text: widget.user.phone ?? '');
  late final _position =
      TextEditingController(text: widget.user.position ?? '');
  late final _department =
      TextEditingController(text: widget.user.department ?? '');

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _workEmails.dispose();
    _phone.dispose();
    _position.dispose();
    _department.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Профиль'),
        content: Form(
          key: _formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              key: const Key('profile-edit-name'),
              controller: _name,
              decoration: const InputDecoration(labelText: 'Имя / ник'),
              validator: (value) => (value?.trim().length ?? 0) >= 2
                  ? null
                  : 'Введите минимум 2 символа',
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('profile-edit-email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Основная почта'),
              validator: (value) {
                final email = value?.trim() ?? '';
                return email.contains('@') && email.contains('.')
                    ? null
                    : 'Введите корректную почту';
              },
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('profile-work-emails'),
              controller: _workEmails,
              keyboardType: TextInputType.emailAddress,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Рабочие почты',
                hintText: 'Одна почта на строку',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                const RussianPhoneFormatter(),
              ],
              maxLength: 18,
              validator: (value) {
                final phone = value?.trim() ?? '';
                if (phone.isEmpty ||
                    RegExp(r'^\+7 \(\d{3}\)-\d{3}-\d{2}-\d{2}$')
                        .hasMatch(phone)) {
                  return null;
                }
                return 'Введите номер в формате +7 (000)-000-00-00';
              },
              decoration: const InputDecoration(
                labelText: 'Телефон',
                hintText: '+7 (000)-000-00-00',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _position,
              decoration: const InputDecoration(labelText: 'Должность'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _department,
              decoration: const InputDecoration(labelText: 'Отдел'),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена')),
          FilledButton(onPressed: _save, child: const Text('Сохранить')),
        ],
      );

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final workEmails = _workEmails.text
        .split(RegExp(r'[\n,;]+'))
        .map((email) => email.trim())
        .where((email) => email.isNotEmpty)
        .toList();
    Navigator.pop(
      context,
      _ProfileEditResult(
        _name.text.trim(),
        _email.text.trim(),
        workEmails,
        _phone.text.trim().isEmpty ? null : _phone.text.trim(),
        _position.text.trim().isEmpty ? null : _position.text.trim(),
        _department.text.trim().isEmpty ? null : _department.text.trim(),
      ),
    );
  }
}

class _ProfileEditResult {
  const _ProfileEditResult(
    this.name,
    this.email,
    this.workEmails,
    this.phone,
    this.position,
    this.department,
  );
  final String name;
  final String email;
  final List<String> workEmails;
  final String? phone;
  final String? position;
  final String? department;
}

class _PasswordEditorDialog extends StatefulWidget {
  const _PasswordEditorDialog();

  @override
  State<_PasswordEditorDialog> createState() => _PasswordEditorDialogState();
}

class _PasswordEditorDialogState extends State<_PasswordEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  final _oldPassword = TextEditingController();
  final _newPassword = TextEditingController();

  @override
  void dispose() {
    _oldPassword.dispose();
    _newPassword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Сменить пароль'),
        content: Form(
          key: _formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              key: const Key('old-password'),
              controller: _oldPassword,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Старый пароль'),
              validator: (value) => value == null || value.isEmpty
                  ? 'Введите старый пароль'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('new-password'),
              controller: _newPassword,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Новый пароль'),
              validator: (value) =>
                  (value?.length ?? 0) >= 8 ? null : 'Минимум 8 символов',
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена')),
          FilledButton(onPressed: _save, child: const Text('Сохранить')),
        ],
      );

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
        context, _PasswordChangeResult(_oldPassword.text, _newPassword.text));
  }
}

class _PasswordChangeResult {
  const _PasswordChangeResult(this.oldPassword, this.newPassword);
  final String oldPassword;
  final String newPassword;
}

class _RoleTile extends StatelessWidget {
  const _RoleTile({
    required this.role,
    required this.canManage,
    required this.onEdit,
    required this.onDelete,
  });

  final GroupRole role;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(15, 13, 8, 13),
        decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: const Color(0xFFDCE4DC)),
            borderRadius: BorderRadius.circular(8)),
        child: Row(children: [
          const Icon(Icons.badge_outlined, color: Color(0xFF24543F)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(role.name,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                Text(_permissionsLabel(role.permissions),
                    style: const TextStyle(
                        color: Color(0xFF68756E), fontSize: 12)),
              ])),
          if (canManage)
            PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'edit') onEdit();
                if (value == 'delete') onDelete();
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'edit', child: Text('Изменить')),
                PopupMenuItem(value: 'delete', child: Text('Удалить')),
              ],
            ),
        ]),
      );
}

class _ProjectTile extends StatelessWidget {
  const _ProjectTile({required this.project, required this.onTap});
  final ProjectSummary project;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFFDCE4DC)),
                borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                      color: const Color(0xFFE6F0E7),
                      borderRadius: BorderRadius.circular(8)),
                  child: const Icon(Icons.folder_outlined,
                      color: Color(0xFF24543F))),
              const SizedBox(width: 13),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(project.name,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (project.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(project.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Color(0xFF68756E), fontSize: 13)),
                    ],
                  ])),
              const SizedBox(width: 8),
              Icon(project.isMember ? Icons.chevron_right : Icons.lock_outline,
                  color: const Color(0xFF68756E)),
            ]),
          ),
        ),
      );
}

class _RoleEditorDialog extends StatefulWidget {
  const _RoleEditorDialog({this.role});
  final GroupRole? role;

  @override
  State<_RoleEditorDialog> createState() => _RoleEditorDialogState();
}

class _RoleEditorDialogState extends State<_RoleEditorDialog> {
  late final _name = TextEditingController(text: widget.role?.name ?? '');
  late final Set<String> _permissions = {...?widget.role?.permissions};

  static const _permissionLabels = {
    'task.create': 'Создавать и назначать задачи',
    'task.edit': 'Редактировать задачи',
    'task.delete': 'Удалять задачи',
    'group.invite': 'Приглашать участников в рабочую группу',
  };

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.role == null ? 'Новая роль' : 'Изменить роль'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                key: const Key('role-name'),
                controller: _name,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Название роли'),
              ),
              const SizedBox(height: 10),
              for (final entry in _permissionLabels.entries)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _permissions.contains(entry.key),
                  title: Text(entry.value),
                  controlAffinity: ListTileControlAffinity.leading,
                  onChanged: (enabled) => setState(() {
                    if (enabled == true) {
                      _permissions.add(entry.key);
                    } else {
                      _permissions.remove(entry.key);
                    }
                  }),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена')),
          FilledButton(
            onPressed: _name.text.trim().length < 2 ? null : _save,
            child: const Text('Сохранить'),
          ),
        ],
      );

  void _save() => Navigator.pop(
        context,
        _RoleFormResult(_name.text.trim(), _permissions.toList()..sort()),
      );
}

class _RoleFormResult {
  const _RoleFormResult(this.name, this.permissions);
  final String name;
  final List<String> permissions;
}

class _ProjectEditorDialog extends StatefulWidget {
  const _ProjectEditorDialog();

  @override
  State<_ProjectEditorDialog> createState() => _ProjectEditorDialogState();
}

class _ProjectEditorDialogState extends State<_ProjectEditorDialog> {
  final _name = TextEditingController();
  final _description = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Новый проект'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: _name,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Название')),
            const SizedBox(height: 12),
            TextField(
                controller: _description,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Описание')),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: _name.text.trim().length < 2
                  ? null
                  : () => Navigator.pop(
                        context,
                        _ProjectFormResult(
                            _name.text.trim(), _description.text.trim()),
                      ),
              child: const Text('Создать')),
        ],
      );
}

class _ProjectFormResult {
  const _ProjectFormResult(this.name, this.description);
  final String name;
  final String description;
}

class _UserIdDialog extends StatefulWidget {
  const _UserIdDialog();

  @override
  State<_UserIdDialog> createState() => _UserIdDialogState();
}

class _UserIdDialogState extends State<_UserIdDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Пригласить участника'),
        content: TextField(
          key: const Key('invite-user-id'),
          controller: _controller,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[A-Fa-f0-9]')),
            LengthLimitingTextInputFormatter(8),
          ],
          decoration: const InputDecoration(
            labelText: 'ID пользователя',
            prefixText: 'USR-',
            hintText: 'A13F09D2',
            helperText: '8 символов: цифры и латинские A–F',
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена')),
          FilledButton(
            key: const Key('send-invite'),
            onPressed: _controller.text.length == 8 ? _submit : null,
            child: const Text('Отправить'),
          ),
        ],
      );

  void _submit() {
    if (_controller.text.length != 8) return;
    Navigator.pop(context, 'USR-${_controller.text.toUpperCase()}');
  }
}

class _TextEntryDialog extends StatefulWidget {
  const _TextEntryDialog({
    required this.title,
    required this.label,
    required this.action,
    this.hint,
  });

  final String title;
  final String label;
  final String action;
  final String? hint;

  @override
  State<_TextEntryDialog> createState() => _TextEntryDialogState();
}

class _TextEntryDialogState extends State<_TextEntryDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _controller,
          autofocus: true,
          decoration:
              InputDecoration(labelText: widget.label, hintText: widget.hint),
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(context, _controller.text.trim()),
              child: Text(widget.action)),
        ],
      );
}

Future<String?> _showTextDialog(
        BuildContext context, String title, String label, String action,
        {String? hint}) =>
    showDialog<String>(
      context: context,
      builder: (context) => _TextEntryDialog(
          title: title, label: label, action: action, hint: hint),
    );

String _permissionsLabel(List<String> permissions) {
  const names = {
    'task.create': 'Создание задач',
    'task.edit': 'Редактирование',
    'task.delete': 'Удаление',
    'group.invite': 'Приглашение участников',
  };
  if (permissions.isEmpty) return 'Без разрешений на задачи';
  return permissions
      .map((permission) => names[permission] ?? permission)
      .join(' · ');
}

class _GroupTile extends StatelessWidget {
  const _GroupTile({required this.group, required this.onTap});
  final WorkGroup group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFFDCE4DC)),
                borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: const Color(0xFFE6F0E7),
                    borderRadius: BorderRadius.circular(8)),
                child: Text(_initials(group.name),
                    style: const TextStyle(
                        color: Color(0xFF24543F), fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(group.name,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 5),
                      Text('${group.memberCount} участников',
                          style: const TextStyle(
                              color: Color(0xFF68756E), fontSize: 13)),
                    ]),
              ),
              if (group.isAdmin)
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Icon(Icons.admin_panel_settings_outlined,
                      color: Color(0xFF24543F), size: 19),
                ),
              const Icon(Icons.chevron_right, color: Color(0xFF68756E)),
            ]),
          ),
        ),
      );
}

class _PageWidth extends StatelessWidget {
  const _PageWidth({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: child,
        ),
      );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState(
      {required this.icon,
      required this.title,
      required this.message,
      this.action,
      this.onAction});
  final IconData icon;
  final String title;
  final String message;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 42, color: const Color(0xFF65816E)),
            const SizedBox(height: 14),
            Text(title,
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 7),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF68756E))),
            if (action != null && onAction != null) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                  onPressed: onAction,
                  icon: const Icon(Icons.add),
                  label: Text(action!)),
            ],
          ]),
        ),
      );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_outlined,
              size: 38, color: Color(0xFF9A5A43)),
          const SizedBox(height: 12),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(message, textAlign: TextAlign.center)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Повторить')),
        ]),
      );
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 15),
        decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0xFFDCE4DC)))),
        child: Row(children: [
          Expanded(
              child: Text(label,
                  style: const TextStyle(color: Color(0xFF68756E)))),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
      );
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, this.size = 40});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => CircleAvatar(
        radius: size / 2,
        backgroundColor: const Color(0xFFD7E8D8),
        child: Text(_initials(name),
            style: TextStyle(
                color: const Color(0xFF24543F),
                fontSize: size * .32,
                fontWeight: FontWeight.w800)),
      );
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) => Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
            color: const Color(0xFF24543F),
            borderRadius: BorderRadius.circular(9)),
        child: const Icon(Icons.check_rounded, color: Colors.white, size: 21),
      );
}

class _NotificationBadge extends StatelessWidget {
  const _NotificationBadge({required this.count, this.selected = false});
  final int count;
  final bool selected;

  @override
  Widget build(BuildContext context) =>
      Stack(clipBehavior: Clip.none, children: [
        Icon(selected ? Icons.notifications : Icons.notifications_outlined),
        if (count > 0)
          Positioned(
            top: -5,
            right: -7,
            child: Container(
              constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                  color: const Color(0xFFC85B45),
                  borderRadius: BorderRadius.circular(10)),
              alignment: Alignment.center,
              child: Text(count > 9 ? '9+' : '$count',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w700)),
            ),
          ),
      ]);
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
