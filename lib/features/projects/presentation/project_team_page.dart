// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/app_loader.dart';
import '../../users/domain/user_profile.dart';
import '../domain/project_member.dart';
import '../domain/project_policy.dart';
import 'project_providers.dart';

class ProjectTeamPage extends ConsumerStatefulWidget {
  const ProjectTeamPage({required this.projectId, super.key});
  final String projectId;
  @override
  ConsumerState<ProjectTeamPage> createState() => _ProjectTeamPageState();
}

class _ProjectTeamPageState extends ConsumerState<ProjectTeamPage> {
  String? _manager;
  String? _supervisor;
  final _clients = <String>{};
  final _workers = <String>{};
  bool _loaded = false;

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectProvider(widget.projectId)).valueOrNull;
    final memberList =
        ref.watch(projectMembersProvider(widget.projectId)).valueOrNull;
    final actor = ref.watch(currentUserProvider);
    if (project == null || memberList == null || actor == null)
      return const Scaffold(body: AppLoader());
    final isAdmin = actor.role == UserRole.admin;
    List<UserProfile> people(UserRole role) => (isAdmin
            ? ref.watch(activeUsersProvider(role))
            : ref.watch(projectAssignableUsersProvider(
                (projectId: project.id, role: role))))
        .valueOrNull ?? const [];
    final supervisors = people(UserRole.supervisor);
    final managers = people(UserRole.manager);
    final clients = people(UserRole.client);
    final workers = people(UserRole.worker);
    final canManage = ProjectPolicy.canManageProjectTeam(actor, project);
    if (!canManage)
      return const Scaffold(
          body: Center(
              child: Text('No tienes permiso para gestionar el equipo.')));
    if (!_loaded) {
      _loaded = true;
      _manager = project.managerId;
      _supervisor = project.supervisorId;
      _clients.addAll(memberList
          .where((m) => m.role == ProjectMemberRole.client)
          .map((m) => m.userId));
      _workers.addAll(memberList
          .where((m) => m.role == ProjectMemberRole.worker)
          .map((m) => m.userId));
    }
    final action = ref.watch(projectActionProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Equipo de obra')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text(
              'El gestor es obligatorio. Supervisor, clientes y trabajadores se pueden asignar cuando se definan.'),
          const SizedBox(height: 18),
          DropdownButtonFormField<String>(
            initialValue: _manager?.isEmpty ?? true ? null : _manager,
            decoration: const InputDecoration(labelText: 'GESTOR *'),
            items: managers
                .map((u) => DropdownMenuItem(value: u.uid, child: Text(u.fullName)))
                .toList(),
            onChanged: isAdmin ? (id) => setState(() => _manager = id) : null,
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _supervisor?.isEmpty ?? true ? null : _supervisor,
            decoration: const InputDecoration(labelText: 'SUPERVISOR'),
            items: supervisors
                .map((u) =>
                    DropdownMenuItem(value: u.uid, child: Text(u.fullName)))
                .toList(),
            onChanged:
                isAdmin ? (id) => setState(() => _supervisor = id) : null,
          ),
          _TeamSelector(
              title: 'Clientes',
              users: clients,
              selected: _clients,
              enabled: isAdmin,
              onChanged: () => setState(() {})),
          _TeamSelector(
              title: 'Trabajadores',
              users: workers,
              selected: _workers,
              enabled: true,
              onChanged: () => setState(() {})),
          if (action.hasError)
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('${action.error}',
                    style: const TextStyle(color: AppColors.danger))),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: action.isLoading
                ? null
                : () async {
                    final ok = await ref
                        .read(projectActionProvider.notifier)
                        .setMembers(project, _manager ?? '', _supervisor ?? '',
                            _clients.toList(), _workers.toList());
                    if (!context.mounted || !ok) return;
                    Navigator.of(context).pop();
                  },
            child: Text(action.isLoading ? 'Guardando...' : 'Guardar equipo'),
          ),
        ],
      ),
    );
  }
}

class _TeamSelector extends StatelessWidget {
  const _TeamSelector(
      {required this.title,
      required this.users,
      required this.selected,
      required this.enabled,
      required this.onChanged});
  final String title;
  final List<UserProfile> users;
  final Set<String> selected;
  final bool enabled;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 7),
          Wrap(
              spacing: 7,
              runSpacing: 6,
              children: users
                  .map((user) => FilterChip(
                        label: Text(user.fullName),
                        selected: selected.contains(user.uid),
                        onSelected: !enabled
                            ? null
                            : (yes) {
                                yes
                                    ? selected.add(user.uid)
                                    : selected.remove(user.uid);
                                onChanged();
                              },
                      ))
                  .toList()),
        ]),
      );
}
