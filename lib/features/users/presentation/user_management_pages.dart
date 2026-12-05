import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_error_state.dart';
import '../../../shared/widgets/app_navigation_drawer.dart';
import '../../../shared/widgets/primary_button.dart';
import '../data/user_management_repository.dart';
import '../data/user_repository.dart';
import '../domain/user_profile.dart';
import 'user_management_providers.dart';

class UsersPage extends ConsumerStatefulWidget {
  const UsersPage({super.key});
  @override
  ConsumerState<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends ConsumerState<UsersPage> {
  UserRole? _role;
  bool? _active;
  String _search = '';

  /// Deployment maintenance: rebuilds the directory Gestor/Supervisor use to
  /// assign people and the Trabajador task views for pre-existing data.
  Future<void> _syncProjections() async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('Sincronizando datos de asignación...')));
    final result = await ref.read(userManagementControllerProvider.notifier).syncProjections();
    if (!mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(result == null
        ? 'No fue posible sincronizar. Intenta nuevamente.'
        : 'Sincronización completa: ${result.users} usuarios y ${result.tasks} tareas.')));
  }

  @override
  Widget build(BuildContext context) {
    final users = ref.watch(managedUsersProvider((role: _role, active: _active)));
    return AppNavigationScaffold(
      title: 'Usuarios',
      actions: [
        PopupMenuButton<String>(
          tooltip: 'Mantenimiento',
          onSelected: (_) => _syncProjections(),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'sync', child: Text('Sincronizar datos de asignación')),
          ],
        ),
      ],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/admin/users/new'),
        icon: const Icon(Icons.person_add_alt_1_outlined), label: const Text('Agregar usuario'),
      ),
      body: users.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => AppErrorState(
          error: error, title: 'No pudimos cargar los usuarios.',
          onRetry: () => ref.invalidate(managedUsersProvider((role: _role, active: _active))),
        ),
        data: (items) {
          final needle = _search.trim().toLowerCase();
          final visible = items.where((user) => needle.isEmpty ||
              user.fullName.toLowerCase().contains(needle) || user.email.toLowerCase().contains(needle)).toList();
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(managedUsersProvider((role: _role, active: _active))),
            child: ListView(padding: const EdgeInsets.fromLTRB(18, 12, 18, 96), children: [
              TextField(
                onChanged: (value) => setState(() => _search = value),
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar en los usuarios cargados'),
              ),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 6, children: [
                DropdownButton<UserRole?>(
                  value: _role, hint: const Text('Todos los roles'),
                  items: [const DropdownMenuItem(value: null, child: Text('Todos los roles')),
                    ...UserRole.values.map((role) => DropdownMenuItem(value: role, child: Text(role.label)))],
                  onChanged: (value) => setState(() => _role = value),
                ),
                DropdownButton<bool?>(
                  value: _active, hint: const Text('Todos los estados'),
                  items: const [DropdownMenuItem(value: null, child: Text('Todos los estados')),
                    DropdownMenuItem(value: true, child: Text('Activos')),
                    DropdownMenuItem(value: false, child: Text('Inactivos'))],
                  onChanged: (value) => setState(() => _active = value),
                ),
              ]),
              const Padding(
                padding: EdgeInsets.only(top: 8, bottom: 10),
                child: Text('La búsqueda se aplica solo a los primeros 50 resultados cargados.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ),
              if (visible.isEmpty) const Padding(
                padding: EdgeInsets.only(top: 60), child: AppEmptyState(message: 'No hay usuarios registrados.', icon: Icons.people_outline),
              ),
              ...visible.map((user) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _UserTile(user: user, onTap: () => context.push('/admin/users/${user.uid}')),
              )),
            ]),
          );
        },
      ),
    );
  }
}

class UserDetailPage extends ConsumerWidget {
  const UserDetailPage({required this.uid, super.key});
  final String uid;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userRepositoryProvider).watchByUid(uid);
    return StreamBuilder<UserProfile?>(stream: user, builder: (context, snapshot) {
      if (snapshot.hasError) return Scaffold(appBar: AppBar(), body: AppErrorState(error: snapshot.error!));
      if (snapshot.connectionState == ConnectionState.waiting) return const Scaffold(body: Center(child: CircularProgressIndicator()));
      final profile = snapshot.data;
      if (profile == null) return const Scaffold(body: AppEmptyState(message: 'El usuario ya no existe.'));
      return _UserDetailContent(user: profile);
    });
  }
}

class _UserDetailContent extends ConsumerWidget {
  const _UserDetailContent({required this.user});
  final UserProfile user;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final assigned = ref.watch(_assignedProjectsProvider(user.uid));
    final currentUid = ref.watch(accessStateProvider).valueOrNull?.user?.uid;
    final action = ref.watch(userManagementControllerProvider);
    final busy = action.isLoading;
    return Scaffold(
      appBar: AppBar(title: const Text('Detalle de usuario')),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [CircleAvatar(backgroundColor: AppColors.primary, child: Text(_initials(user.fullName))), const SizedBox(width: 12),
            Expanded(child: Text(user.fullName, style: Theme.of(context).textTheme.titleLarge)), _Status(active: user.isActive)]),
          const Divider(height: 28),
          _Info(label: 'Correo', value: user.email), _Info(label: 'Teléfono', value: user.phoneNumber ?? 'No registrado'),
          _Info(label: 'Rol', value: user.role?.label ?? 'No válido'),
          _Info(label: 'Creado', value: _date(user.createdAt)),
        ])),
        const SizedBox(height: 18), Text('Obras asignadas', style: Theme.of(context).textTheme.titleMedium), const SizedBox(height: 8),
        assigned.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => AppErrorState(error: error),
          data: (projects) => projects.isEmpty
              ? const AppEmptyState(
                  message: 'No tiene obras asignadas.',
                  icon: Icons.apartment_outlined,
                )
              : Column(
                  children: projects
                      .map(
                        (project) => AppCard(
                          padding: const EdgeInsets.all(12),
                          child: ListTile(
                            onTap: () => context.push('/projects/${project.id}/team'),
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.apartment_outlined),
                            title: Text(project.name),
                            subtitle: Text('${project.role} · Gestionar equipo'),
                            trailing: project.isActive
                                ? const Icon(Icons.chevron_right)
                                : const Text('Histórica',
                                    style: TextStyle(color: AppColors.muted)),
                          ),
                        ),
                      )
                      .toList(),
                ),
        ),
        const SizedBox(height: 18),
        OutlinedButton.icon(onPressed: busy ? null : () => context.push('/admin/users/${user.uid}/edit'), icon: const Icon(Icons.edit_outlined), label: const Text('Editar usuario')),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: busy ? null : () => _reset(context, ref), icon: const Icon(Icons.lock_reset_outlined), label: const Text('Restablecer acceso')),
        const SizedBox(height: 8),
        if (user.uid != currentUid) FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: user.isActive ? AppColors.danger : AppColors.green),
          onPressed: busy ? null : () => _changeState(context, ref),
          icon: Icon(user.isActive ? Icons.person_off_outlined : Icons.person_add_alt_1_outlined),
          label: Text(user.isActive ? 'Desactivar usuario' : 'Activar usuario'),
        ),
        if (action.hasError) Padding(padding: const EdgeInsets.only(top: 12), child: Text('No fue posible completar la operación. Intenta nuevamente.', style: TextStyle(color: Theme.of(context).colorScheme.error))),
      ]),
    );
  }
  Future<void> _reset(BuildContext context, WidgetRef ref) async {
    final accepted = await _confirm(context, '¿Restablecer acceso?', 'Se enviará un correo a ${user.email} para que defina una nueva contraseña.');
    if (accepted != true) return;
    final ok = await ref.read(userManagementControllerProvider.notifier).resetAccess(user);
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? 'Correo de restablecimiento enviado.' : 'No fue posible restablecer el acceso.')));
  }
  Future<void> _changeState(BuildContext context, WidgetRef ref) async {
    final verb = user.isActive ? 'desactivar' : 'activar';
    final accepted = await _confirm(context, '¿${verb[0].toUpperCase()}${verb.substring(1)} usuario?', user.isActive ? 'Conservará su historial y sus asignaciones deberán revisarse.' : 'Podrá volver a ingresar con su cuenta.');
    if (accepted != true) return;
    final ok = await ref.read(userManagementControllerProvider.notifier).setActive(user, !user.isActive);
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? 'Usuario ${user.isActive ? 'desactivado' : 'activado'}.' : 'No fue posible actualizar el usuario.')));
  }
}

class UserFormPage extends ConsumerStatefulWidget {
  const UserFormPage({this.uid, super.key});
  final String? uid;
  @override
  ConsumerState<UserFormPage> createState() => _UserFormPageState();
}

class _UserFormPageState extends ConsumerState<UserFormPage> {
  final _form = GlobalKey<FormState>(); final _name = TextEditingController(); final _email = TextEditingController(); final _phone = TextEditingController();
  UserRole? _role; bool _loaded = false;
  @override void dispose() { _name.dispose(); _email.dispose(); _phone.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final existing = widget.uid == null ? null : ref.watch(userRepositoryProvider).watchByUid(widget.uid!);
    if (existing != null) {
      return StreamBuilder<UserProfile?>(stream: existing, builder: (context, snap) {
      if (snap.connectionState == ConnectionState.waiting) return const Scaffold(body: Center(child: CircularProgressIndicator()));
      final value = snap.data; if (value == null) return const Scaffold(body: AppEmptyState(message: 'El usuario ya no existe.'));
      _load(value); return _formBody(value);
      });
    }
    return _formBody(null);
  }
  void _load(UserProfile user) { if (_loaded) return; _loaded = true; _name.text = user.fullName; _email.text = user.email; _phone.text = user.phoneNumber ?? ''; _role = user.role; }
  Widget _formBody(UserProfile? existing) {
    final busy = ref.watch(userManagementControllerProvider).isLoading;
    return Scaffold(appBar: AppBar(title: Text(existing == null ? 'Agregar usuario' : 'Editar usuario')), body: Form(key: _form, child: ListView(padding: const EdgeInsets.all(18), children: [
      TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Nombre completo'), validator: (v) => (v == null || v.trim().isEmpty) ? 'El nombre es obligatorio' : null),
      const SizedBox(height: 14), TextFormField(controller: _email, enabled: existing == null, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Correo electrónico'), validator: Validators.email),
      const SizedBox(height: 14), TextFormField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Teléfono (opcional)')),
      const SizedBox(height: 14), DropdownButtonFormField<UserRole>(initialValue: _role, decoration: const InputDecoration(labelText: 'Rol'), items: UserRole.values.map((r) => DropdownMenuItem(value: r, child: Text(r.label))).toList(), onChanged: busy ? null : (v) => setState(() => _role = v), validator: (v) => v == null ? 'El rol es obligatorio' : null),
      if (existing != null) const Padding(padding: EdgeInsets.only(top: 12), child: Text('El correo se mantiene en solo lectura para no desincronizar Authentication.', style: TextStyle(color: AppColors.muted, fontSize: 12))),
      const SizedBox(height: 28), PrimaryButton(label: existing == null ? 'Crear usuario' : 'Guardar cambios', loading: busy, onPressed: busy ? null : () => _submit(existing)),
    ])));
  }
  Future<void> _submit(UserProfile? existing) async {
    if (!_form.currentState!.validate() || _role == null) return;
    if (existing != null && existing.role != _role) {
      final accepted = await _confirm(context, '¿Cambiar el rol de este usuario?', 'Este cambio modificará sus permisos dentro de la aplicación.'); if (accepted != true) return;
    }
    final controller = ref.read(userManagementControllerProvider.notifier);
    String successMessage = 'Usuario actualizado.';
    final bool ok;
    if (existing == null) {
      final created = await controller.create(ManagedUserDraft(fullName: _name.text, email: _email.text, role: _role!, phoneNumber: _phone.text.isEmpty ? null : _phone.text));
      ok = created != null;
      successMessage = created?.invitationSent == true
          ? 'Usuario creado. Enviamos un correo para que defina su contraseña.'
          : 'Usuario creado, pero no se pudo enviar el correo. Usa "Restablecer acceso" para reenviarlo.';
    } else {
      ok = await controller.update(existing, fullName: _name.text, phoneNumber: _phone.text.isEmpty ? null : _phone.text, role: _role);
    }
    if (!mounted) return;
    if (ok) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(successMessage))); context.pop(); }
    else { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No fue posible guardar. Verifica los datos e intenta nuevamente.'))); }
  }
}

class _UserTile extends StatelessWidget { const _UserTile({required this.user, required this.onTap}); final UserProfile user; final VoidCallback onTap;
  @override Widget build(BuildContext context) => AppCard(child: ListTile(onTap: onTap, contentPadding: EdgeInsets.zero, leading: CircleAvatar(backgroundColor: AppColors.primary, child: Text(_initials(user.fullName))), title: Text(user.fullName), subtitle: Text('${user.role?.label ?? 'Rol inválido'}\n${user.email}'), isThreeLine: true, trailing: _Status(active: user.isActive)));
}
class _Status extends StatelessWidget { const _Status({required this.active}); final bool active; @override Widget build(BuildContext context) => Text(active ? 'Activo' : 'Inactivo', style: TextStyle(color: active ? AppColors.green : AppColors.danger, fontWeight: FontWeight.w700)); }
class _Info extends StatelessWidget { const _Info({required this.label, required this.value}); final String label, value; @override Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(children: [Text(label, style: const TextStyle(color: AppColors.muted)), const Spacer(), Flexible(child: Text(value, textAlign: TextAlign.right))])); }
class _AssignedProject { const _AssignedProject(this.id, this.name, this.role, this.isActive); final String id, name, role; final bool isActive; }
final _assignedProjectsProvider = StreamProvider.autoDispose.family<List<_AssignedProject>, String>((ref, uid) => FirebaseFirestore.instance.collection('project_members').where('userId', isEqualTo: uid).snapshots().asyncMap((members) async { final docs = await Future.wait(members.docs.map((m) => FirebaseFirestore.instance.collection('projects').doc(m.data()['projectId'] as String? ?? '').get())); return [for (var i = 0; i < members.docs.length; i++) _AssignedProject((members.docs[i].data()['projectId'] as String?) ?? '', (docs[i].data()?['name'] as String?) ?? 'Obra eliminada', (members.docs[i].data()['projectRole'] as String?) ?? 'Sin rol', members.docs[i].data()['isActive'] == true)]; }));
String _initials(String value) => value.trim().split(RegExp(r'\s+')).where((v) => v.isNotEmpty).take(2).map((v) => v[0].toUpperCase()).join();
String _date(Timestamp? timestamp) { if (timestamp == null) return 'No disponible'; final date = timestamp.toDate(); return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}'; }
Future<bool?> _confirm(BuildContext context, String title, String message) => showDialog<bool>(context: context, builder: (context) => AlertDialog(title: Text(title), content: Text(message), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirmar'))]));
