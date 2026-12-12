// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_error_mapper.dart';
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
  final _managers = <String>{};
  final _supervisors = <String>{};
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
      _managers.addAll(project.managers);
      _supervisors.addAll(project.supervisors);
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
              'Al menos un gestor es obligatorio. Puedes asignar varios gestores y supervisores; clientes y trabajadores se asignan cuando se definan.'),
          _TeamSelector(
              title: 'Gestores *',
              users: managers,
              selected: _managers,
              enabled: isAdmin,
              onChanged: () => setState(() {})),
          _TeamSelector(
              title: 'Supervisores',
              users: supervisors,
              selected: _supervisors,
              enabled: isAdmin,
              onChanged: () => setState(() {})),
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
                child: Text(AppErrorMapper.message(action.error!),
                    style: const TextStyle(color: AppColors.danger))),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: action.isLoading
                ? null
                : () async {
                    final ok = await ref
                        .read(projectActionProvider.notifier)
                        .setMembers(project, _ordered(_managers, project.managers),
                            _ordered(_supervisors, project.supervisors),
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

/// Conserva el orden actual para que el principal (el primero) no cambie si
/// sigue seleccionado; los nuevos van al final.
List<String> _ordered(Set<String> selected, List<String> current) => [
      ...current.where(selected.contains),
      ...selected.where((id) => !current.contains(id)),
    ];

/// Selector de varias personas con chips.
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
