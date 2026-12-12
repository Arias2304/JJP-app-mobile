// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/stream_utils.dart';
import '../../users/domain/user_profile.dart';
import '../domain/project.dart';
import '../domain/project_member.dart';
import '../domain/project_task.dart';
import '../domain/task_objective.dart';
import '../domain/project_objective.dart';
import '../domain/project_activity.dart';
import '../../project_timeline/data/project_timeline_repository.dart';
import '../../project_timeline/domain/project_timeline_event.dart';

class ProjectDraft {
  const ProjectDraft(
      {required this.projectNumber,
      required this.name,
      required this.complexName,
      required this.address,
      required this.city,
      required this.startDate,
      required this.estimatedEndDate,
      this.managerId = '',
      this.supervisorId = '',
      this.managerIds = const [],
      this.supervisorIds = const [],
      this.clientIds = const [],
      this.workerIds = const [],
      this.budgetAmount,
      required this.initialTasks,
      this.initialObjective,
      this.initialActivity,
      this.structureFromQuote = false,
      this.executionBusinessDays});
  /// Días hábiles de ejecución con los que se calculó [estimatedEndDate].
  final int? executionBusinessDays;
  final String projectNumber, name, complexName, address, city, managerId, supervisorId;
  final DateTime startDate, estimatedEndDate;
  final List<String> clientIds, workerIds;

  /// Gestores y supervisores adicionales. [managers] y [supervisors] unen el
  /// principal (managerId/supervisorId) con estas listas.
  final List<String> managerIds, supervisorIds;
  List<String> get managers =>
      {if (managerId.isNotEmpty) managerId, ...managerIds}.toList();
  List<String> get supervisors =>
      {if (supervisorId.isNotEmpty) supervisorId, ...supervisorIds}.toList();
  /// Kept only to read/write explicitly preserved legacy data.
  final num? budgetAmount;
  final List<TaskDraft> initialTasks;
  final ProjectObjectiveDraft? initialObjective;
  final ProjectActivityDraft? initialActivity;

  /// La estructura (objetivos y actividades) sale de la cotización, que se
  /// importa justo después de crear la obra. En ese caso no se crean objetivo,
  /// actividad ni tarea iniciales.
  final bool structureFromQuote;

  String? validate() {
    if ([projectNumber, name, complexName, address, city]
        .any((value) => value.trim().isEmpty))
      return 'Completa todos los datos generales de la obra.';
    if (!RegExp(r'^\d+$').hasMatch(projectNumber.trim()))
      return 'El número de obra solo puede contener dígitos.';
    if (estimatedEndDate.isBefore(startDate))
      return 'La fecha estimada no puede ser anterior al inicio.';
    if (executionBusinessDays != null && executionBusinessDays! <= 0)
      return 'Los días hábiles de ejecución deben ser mayores que cero.';
    // Solo el gestor es obligatorio al crear: supervisor, clientes y
    // trabajadores se asignan después desde "Gestionar equipo".
    if (managers.isEmpty) return 'Debes seleccionar al menos un gestor.';
    if (budgetAmount != null && budgetAmount! < 0)
      return 'El presupuesto debe ser mayor o igual a cero.';
    if (structureFromQuote) {
      if (initialObjective != null ||
          initialActivity != null ||
          initialTasks.isNotEmpty)
        return 'Con cotización, la estructura inicial se crea desde el Excel.';
      return null;
    }
    if (initialObjective == null ||
        initialActivity == null ||
        initialTasks.isEmpty)
      return 'La obra debe tener al menos un objetivo, una actividad y una tarea inicial.';
    final objectiveError = initialObjective!.validate();
    if (objectiveError != null) return objectiveError;
    final activityError = initialActivity!.validate();
    if (activityError != null) return activityError;
    for (final task in initialTasks) {
      if (task.title.trim().isEmpty || task.description.trim().isEmpty)
        return 'Cada tarea debe tener título y descripción.';
      // La tarea inicial puede quedar sin trabajadores; si trae alguno, debe
      // pertenecer a la obra.
      if (task.assignedUserIds.any((id) => !workerIds.contains(id)))
        return 'Solo puedes asignar trabajadores de la obra.';
      final scheduleError = task.validateSchedule();
      if (scheduleError != null) return scheduleError;
    }
    return null;
  }
}

abstract interface class ProjectRepository {
  Stream<List<Project>> watchForUser(UserProfile user);
  Stream<Project?> watchById(String id);
  Stream<List<ProjectMember>> watchMembers(String projectId);
  Future<String> create(ProjectDraft draft, UserProfile actor);
  Future<void> updateProject(
      Project project, Map<String, dynamic> changes, UserProfile actor);
  /// Obras eliminadas (borrado lógico). Solo Admin.
  Stream<List<Project>> watchDeleted(UserProfile actor);
  /// Oculta la obra para todos los roles y conserva sus datos. Solo Admin.
  Future<void> softDelete(Project project, UserProfile actor);
  /// Revierte [softDelete]. Solo Admin.
  Future<void> restore(Project project, UserProfile actor);
  Future<void> setMembers(
      {required Project project,
      required List<String> managerIds,
      required List<String> supervisorIds,
      required List<String> clientIds,
      required List<String> workerIds,
      required UserProfile actor});
}

class FirestoreProjectRepository implements ProjectRepository {
  FirestoreProjectRepository(this._firestore);
  final FirebaseFirestore _firestore;
  CollectionReference<Map<String, dynamic>> get _projects =>
      _firestore.collection('projects');
  CollectionReference<Map<String, dynamic>> get _members =>
      _firestore.collection('project_members');
  CollectionReference<Map<String, dynamic>> get _tasks =>
      _firestore.collection('tasks');
  CollectionReference<Map<String, dynamic>> get _objectives =>
      _firestore.collection('project_objectives');
  CollectionReference<Map<String, dynamic>> get _activities =>
      _firestore.collection('project_activities');
  CollectionReference<Map<String, dynamic>> get _clientProjects =>
      _firestore.collection('client_projects');
  ProjectTimelineRepository get _timeline =>
      FirestoreProjectTimelineRepository(_firestore);

  Map<String, dynamic> _clientProjectData(Project project) => {
        'projectId': project.id,
        'projectNumber': project.projectNumber,
        'name': project.name,
        'complexName': project.complexName,
        'address': project.address,
        'city': project.city,
        'startDate': Timestamp.fromDate(project.startDate),
        'estimatedEndDate': Timestamp.fromDate(project.estimatedEndDate),
        'status': project.status.value,
      };

  /// Las obras eliminadas se filtran aquí: todas las pantallas (obras,
  /// inicio, calendario, tareas) consumen esta lista y dejan de verlas.
  List<Project> _active(QuerySnapshot<Map<String, dynamic>> snapshot) =>
      snapshot.docs
          .map(Project.fromFirestore)
          .where((project) => !project.isDeleted)
          .toList();

  @override
  Stream<List<Project>> watchForUser(UserProfile user) {
    // Client screens consume the safe client_projects projection instead of
    // this internal aggregate, even if a caller accidentally reuses this API.
    if (user.role == UserRole.client) return Stream.value(const <Project>[]);
    if (user.role == UserRole.admin)
      return _projects
          .orderBy('updatedAt', descending: true)
          .snapshots()
          .map(_active);
    if (user.role == UserRole.supervisor)
      return _mergedByPerson('supervisorId', 'supervisorIds', user.uid);
    if (user.role == UserRole.manager)
      return _mergedByPerson('managerId', 'managerIds', user.uid);
    // Workers deliberately cannot read /projects because it contains
    // administrative progress. Their execution screens use worker_task_views
    // instead, which embed only a safe project label.
    return Stream.value(const <Project>[]);
  }

  /// Obras donde [uid] es el principal (campo antiguo) o está en la lista de
  /// responsables. Se unen las dos consultas sin duplicados.
  Stream<List<Project>> _mergedByPerson(
      String singleField, String listField, String uid) {
    final legacy =
        _projects.where(singleField, isEqualTo: uid).snapshots().map(_active);
    final listed = _projects
        .where(listField, arrayContains: uid)
        .snapshots()
        .map(_active);
    return combineLatestLists([legacy, listed]).map((projects) {
      final byId = <String, Project>{
        for (final project in projects) project.id: project,
      };
      return byId.values.toList()
        ..sort((a, b) => (b.updatedAt?.millisecondsSinceEpoch ?? 0)
            .compareTo(a.updatedAt?.millisecondsSinceEpoch ?? 0));
    });
  }

  @override
  Stream<List<Project>> watchDeleted(UserProfile actor) {
    if (actor.role != UserRole.admin) return Stream.value(const <Project>[]);
    return _projects
        .where('isDeleted', isEqualTo: true)
        .snapshots()
        .map((s) => s.docs.map(Project.fromFirestore).toList()
          ..sort((a, b) => (b.deletedAt?.millisecondsSinceEpoch ?? 0)
              .compareTo(a.deletedAt?.millisecondsSinceEpoch ?? 0)));
  }

  @override
  Future<void> softDelete(Project project, UserProfile actor) =>
      _setDeleted(project, actor, deleted: true);

  @override
  Future<void> restore(Project project, UserProfile actor) =>
      _setDeleted(project, actor, deleted: false);

  Future<void> _setDeleted(Project project, UserProfile actor,
      {required bool deleted}) async {
    if (actor.role != UserRole.admin)
      throw StateError('Solo un administrador puede eliminar o restaurar obras.');
    final batch = _firestore.batch();
    batch.update(_projects.doc(project.id), {
      'isDeleted': deleted,
      'deletedAt': deleted ? FieldValue.serverTimestamp() : null,
      'deletedBy': deleted ? actor.uid : null,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    // La proyección del cliente se marca igual para que la obra desaparezca
    // también de su vista (las reglas le niegan leerla mientras esté eliminada).
    batch.set(_clientProjects.doc(project.id),
        {..._clientProjectData(project), 'isDeleted': deleted},
        SetOptions(merge: true));
    await batch.commit();
    await _timeline.recordEvent(ProjectTimelineEventDraft(
      projectId: project.id, type: ProjectTimelineEventType.projectUpdated,
      title: deleted ? 'Obra eliminada' : 'Obra restaurada',
      description: deleted
          ? '${actor.fullName} eliminó la obra. Sus datos se conservan.'
          : '${actor.fullName} restauró la obra.',
      entityType: TimelineEntityType.project, entityId: project.id,
    ), actor);
  }

  @override
  Stream<Project?> watchById(String id) => _projects
      .doc(id)
      .snapshots()
      .map((doc) => doc.exists ? Project.fromFirestore(doc) : null);

  @override
  Stream<List<ProjectMember>> watchMembers(String projectId) => _members
      .where('projectId', isEqualTo: projectId)
      .where('isActive', isEqualTo: true)
      .snapshots()
      .map((s) => s.docs.map(ProjectMember.fromFirestore).toList());

  Future<void> _validatePeople(ProjectDraft draft) async {
    final pairs = <String, UserRole>{
      for (final id in draft.managers) id: UserRole.manager,
      for (final id in draft.supervisors) id: UserRole.supervisor,
    };
    for (final id in draft.clientIds) {
      pairs[id] = UserRole.client;
    }
    for (final id in draft.workerIds) {
      pairs[id] = UserRole.worker;
    }
    final docs = await Future.wait(
        pairs.keys.map((id) => _firestore.collection('users').doc(id).get()));
    for (final doc in docs) {
      final data = doc.data();
      if (!doc.exists ||
          data?['isActive'] != true ||
          data?['role'] != pairs[doc.id]!.value)
        throw StateError(
            'La selección de usuarios no es válida o contiene usuarios inactivos.');
    }
  }

  @override
  Future<String> create(ProjectDraft draft, UserProfile actor) async {
    final validation = draft.validate();
    if (validation != null) throw ArgumentError(validation);
    if (actor.role != UserRole.admin)
      throw StateError('Solo un administrador puede crear obras.');
    await _validatePeople(draft);
    final duplicate = await _projects
        .where('projectNumber', isEqualTo: draft.projectNumber.trim())
        .limit(1)
        .get();
    if (duplicate.docs.isNotEmpty)
      throw StateError('Ya existe una obra con este número.');
    final projectRef = _projects.doc();
    final project = Project(
        id: projectRef.id,
        projectNumber: draft.projectNumber.trim(),
        name: draft.name.trim(),
        complexName: draft.complexName.trim(),
        address: draft.address.trim(),
        city: draft.city.trim(),
        startDate: draft.startDate,
        estimatedEndDate: draft.estimatedEndDate,
        managerId: draft.managers.first,
        supervisorId: draft.supervisors.firstOrNull ?? '',
        managerIds: draft.managers,
        supervisorIds: draft.supervisors,
        clientIds: draft.clientIds,
        status: ProjectStatus.started,
        budgetAmount: draft.budgetAmount,
        coverPhotoUrl: null,
        totalTasks: draft.initialTasks.length,
        completedTasks: 0,
        progressPercentage: 0,
        createdBy: actor.uid,
        executionBusinessDays: draft.executionBusinessDays);
    final batch = _firestore.batch();
    batch.set(projectRef, {
      ...project.toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp()
    });
    // This is a safe projection, not another membership relation. Clients
    // obtain project membership exclusively from project_members.
    batch.set(_clientProjects.doc(projectRef.id), _clientProjectData(project));
    void member(String userId, ProjectMemberRole role) =>
        batch.set(_members.doc('${projectRef.id}_$userId'), {
          'projectId': projectRef.id,
          'userId': userId,
          'projectRole': role.value,
          'isActive': true,
          'assignedAt': FieldValue.serverTimestamp(),
          'assignedBy': actor.uid
        });
    for (final id in draft.managers) {
      member(id, ProjectMemberRole.manager);
    }
    for (final id in draft.supervisors) {
      member(id, ProjectMemberRole.supervisor);
    }
    for (final id in draft.clientIds) {
      member(id, ProjectMemberRole.client);
    }
    for (final id in draft.workerIds) {
      member(id, ProjectMemberRole.worker);
    }
    if (draft.structureFromQuote) {
      await batch.commit();
      await _recordCreated(projectRef.id, project, actor);
      return projectRef.id;
    }
    final objectiveRef = _objectives.doc();
    final objective = ProjectObjective(
        id: objectiveRef.id,
        projectId: projectRef.id,
        title: draft.initialObjective!.title.trim(),
        description: draft.initialObjective!.description.trim(),
        order: draft.initialObjective!.order,
        status: TaskObjectiveStatus.pending,
        weight: draft.initialObjective!.weight,
        createdBy: actor.uid);
    batch.set(objectiveRef, {
      ...objective.toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp()
    });
    final activityRef = _activities.doc();
    final activity = ProjectActivity(
        id: activityRef.id,
        projectId: projectRef.id,
        objectiveId: objectiveRef.id,
        title: draft.initialActivity!.title.trim(),
        description: draft.initialActivity!.description.trim(),
        order: draft.initialActivity!.order,
        status: TaskObjectiveStatus.pending,
        createdBy: actor.uid,
        templateId: draft.initialActivity!.templateId,
        weight: draft.initialActivity!.weight);
    batch.set(activityRef, {
      ...activity.toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp()
    });
    for (final task in draft.initialTasks) {
      final taskRef = _tasks.doc();
      batch.set(taskRef, {
        'projectId': projectRef.id,
        'objectiveId': objectiveRef.id,
        'activityId': activityRef.id,
        'title': task.title.trim(),
        'description': task.description.trim(),
        'assignedUserIds': task.assignedUserIds,
        'priority': task.priority.value,
        'status': TaskStatus.pending.value,
        'dueDate': Timestamp.fromDate(task.dueDate),
        'scheduledStart': task.scheduledStart == null
            ? null
            : Timestamp.fromDate(task.scheduledStart!),
        'scheduledEnd': task.scheduledEnd == null
            ? null
            : Timestamp.fromDate(task.scheduledEnd!),
        'completedAt': null,
        'completedBy': null,
        'progressPercentage': 0,
        if (task.weight != null) 'weight': task.weight,
        'objectivesCount': 0,
        'createdBy': actor.uid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp()
      });
    }
    await batch.commit();
    await _recordCreated(projectRef.id, project, actor);
    return projectRef.id;
  }

  Future<void> _recordCreated(
          String projectId, Project project, UserProfile actor) =>
      _timeline.recordEvent(ProjectTimelineEventDraft(
        projectId: projectId, type: ProjectTimelineEventType.projectCreated,
        title: 'Obra creada', description: '${actor.fullName} creó la obra ${project.name}.',
        entityType: TimelineEntityType.project, entityId: projectId,
        idempotencyKey: 'project_created_$projectId',
      ), actor);

  @override
  Future<void> updateProject(
      Project project, Map<String, dynamic> changes, UserProfile actor) async {
    final isAdmin = actor.role == UserRole.admin;
    if (!isAdmin)
      throw StateError('No tienes permiso para editar esta obra.');
    if (!isAdmin && changes.containsKey('supervisorId'))
      throw StateError(
          'Un supervisor no puede cambiar el supervisor de la obra.');
    if (!isAdmin && changes.containsKey('projectNumber'))
      throw StateError('Un supervisor no puede cambiar el número de obra.');
    if (changes['projectNumber'] is String &&
        !RegExp(r'^\d+$').hasMatch(changes['projectNumber'] as String))
      throw ArgumentError('El número de obra solo puede contener dígitos.');
    DateTime asDate(Object? value, DateTime fallback) => value is Timestamp
        ? value.toDate()
        : value is DateTime
            ? value
            : fallback;
    final start = asDate(changes['startDate'], project.startDate);
    final end = asDate(changes['estimatedEndDate'], project.estimatedEndDate);
    if (end.isBefore(start))
      throw ArgumentError('La fecha estimada no puede ser anterior al inicio.');
    if (changes['budgetAmount'] is num && (changes['budgetAmount'] as num) < 0)
      throw ArgumentError('El presupuesto debe ser mayor o igual a cero.');
    if (changes['startDate'] is DateTime)
      changes['startDate'] =
          Timestamp.fromDate(changes['startDate'] as DateTime);
    if (changes['estimatedEndDate'] is DateTime)
      changes['estimatedEndDate'] =
          Timestamp.fromDate(changes['estimatedEndDate'] as DateTime);
    if (changes['status'] == ProjectStatus.completed.value &&
        project.progressPercentage != 100)
      throw StateError(
          'No puedes finalizar la obra mientras existan tareas pendientes.');
    changes['updatedAt'] = FieldValue.serverTimestamp();
    if (isAdmin) {
      final next = Project(
        id: project.id,
        projectNumber: changes['projectNumber'] as String? ?? project.projectNumber,
        name: changes['name'] as String? ?? project.name,
        complexName: changes['complexName'] as String? ?? project.complexName,
        address: changes['address'] as String? ?? project.address,
        city: changes['city'] as String? ?? project.city,
        startDate: start,
        estimatedEndDate: end,
        managerId: changes['managerId'] as String? ?? project.managerId,
        supervisorId: changes['supervisorId'] as String? ?? project.supervisorId,
        managerIds: project.managerIds,
        supervisorIds: project.supervisorIds,
        clientIds: project.clientIds,
        status: ProjectStatusX.fromValue(changes['status'] ?? project.status.value),
        totalTasks: project.totalTasks,
        completedTasks: project.completedTasks,
        progressPercentage: project.progressPercentage,
        createdBy: project.createdBy,
      );
      final batch = _firestore.batch();
      batch.update(_projects.doc(project.id), changes);
      batch.set(_clientProjects.doc(project.id), _clientProjectData(next), SetOptions(merge: true));
      await batch.commit();
    }
    if (changes.keys.any((key) => key != 'updatedAt')) {
      await _timeline.recordEvent(ProjectTimelineEventDraft(
        projectId: project.id, type: ProjectTimelineEventType.projectUpdated,
        title: 'Obra actualizada', description: '${actor.fullName} actualizó la información de la obra.',
        entityType: TimelineEntityType.project, entityId: project.id,
      ), actor);
    }
  }

  @override
  Future<void> setMembers(
      {required Project project,
      required List<String> managerIds,
      required List<String> supervisorIds,
      required List<String> clientIds,
      required List<String> workerIds,
      required UserProfile actor}) async {
    final allowed = actor.role == UserRole.admin ||
        (actor.role == UserRole.supervisor &&
            project.isSupervisedBy(actor.uid));
    if (!allowed)
      throw StateError('No tienes permiso para gestionar el equipo.');
    if (actor.role != UserRole.admin &&
        !_sameIds(managerIds, project.managers))
      throw StateError('Un supervisor no puede cambiar los gestores de la obra.');
    if (actor.role != UserRole.admin &&
        !_sameIds(supervisorIds, project.supervisors))
      throw StateError(
          'Un supervisor no puede cambiar los supervisores de la obra.');
    if (actor.role != UserRole.admin && !_sameIds(clientIds, project.clientIds))
      throw StateError(
          'Un supervisor no puede cambiar los clientes de la obra.');
    // Solo el gestor es obligatorio: el resto del equipo puede asignarse por
    // etapas después de crear la obra.
    if (managerIds.isEmpty)
      throw ArgumentError('La obra debe conservar al menos un gestor.');
    // Validate people independently; task validation is intentionally not used here.
    await _validateMembershipPeople(
        managerIds, supervisorIds, clientIds, workerIds, actor);
    final current = await _members
        .where('projectId', isEqualTo: project.id)
        .where('isActive', isEqualTo: true)
        .get();
    final desired = <String, ProjectMemberRole>{
      for (final id in managerIds) id: ProjectMemberRole.manager,
      for (final id in supervisorIds) id: ProjectMemberRole.supervisor,
      for (final id in clientIds) id: ProjectMemberRole.client,
      for (final id in workerIds) id: ProjectMemberRole.worker
    };
    final removedWorkers = current.docs
        .where((doc) =>
            doc.data()['projectRole'] == 'worker' &&
            !desired.containsKey(doc.data()['userId']))
        .map((doc) => doc.data()['userId'] as String)
        .toList();
    for (final workerId in removedWorkers) {
      final assigned = await _tasks
          .where('projectId', isEqualTo: project.id)
          .where('assignedUserIds', arrayContains: workerId)
          .get();
      if (assigned.docs
          .any((doc) => doc.data()['status'] != TaskStatus.cancelled.value))
        throw StateError(
            'Este trabajador tiene tareas asignadas. Reasigna o resuelve sus tareas antes de retirarlo de la obra.');
    }
    final batch = _firestore.batch();
    for (final doc in current.docs) {
      final userId = doc.data()['userId'] as String;
      // A supervisor can only manage worker memberships.  Do not rewrite
      // manager/client documents while saving the operational team.
      if (desired[userId] != doc.data()['projectRole'] &&
          (actor.role == UserRole.admin ||
              doc.data()['projectRole'] == ProjectMemberRole.worker.value))
        // Rules require a Supervisor to stamp assignedBy/assignedAt on any
        // worker membership change, including a removal.
        batch.update(doc.reference, {
          'isActive': false,
          'assignedAt': FieldValue.serverTimestamp(),
          'assignedBy': actor.uid,
        });
    }
    for (final entry in desired.entries) {
      if (actor.role != UserRole.admin &&
          entry.value != ProjectMemberRole.worker) continue;
      batch.set(
          _members.doc('${project.id}_${entry.key}'),
          {
            'projectId': project.id,
            'userId': entry.key,
            'projectRole': entry.value.value,
            'isActive': true,
            'assignedAt': FieldValue.serverTimestamp(),
            'assignedBy': actor.uid
          },
          SetOptions(merge: true));
    }
    if (actor.role == UserRole.admin) {
      batch.update(_projects.doc(project.id), {
        'supervisorId': supervisorIds.firstOrNull ?? '',
        'managerId': managerIds.first,
        'supervisorIds': supervisorIds,
        'managerIds': managerIds,
        'clientIds': clientIds,
        'updatedAt': FieldValue.serverTimestamp()
      });
    }
    await batch.commit();
    final old = <String>{for (final doc in current.docs) doc.data()['userId'] as String};
    final added = desired.keys.where((id) => !old.contains(id));
    for (final id in added) {
      await _timeline.recordEvent(ProjectTimelineEventDraft(
        projectId: project.id, type: ProjectTimelineEventType.memberAssigned,
        title: 'Miembro asignado', description: '${actor.fullName} asignó un ${desired[id]!.value} a la obra.',
        entityType: TimelineEntityType.member, entityId: id,
        metadata: {'memberRole': desired[id]!.value},
        // No deterministic key: a worker removed and re-added later is a new
        // assignment, and the audit trail is create-only.
      ), actor);
    }
  }

  Future<void> _validateMembershipPeople(
      List<String> managerIds,
      List<String> supervisorIds,
      List<String> clientIds,
      List<String> workerIds,
      UserProfile actor) async {
    final people = <String, UserRole>{
      for (final id in managerIds) id: UserRole.manager,
      for (final id in supervisorIds) id: UserRole.supervisor,
      for (final id in clientIds) id: UserRole.client,
      for (final id in workerIds) id: UserRole.worker
    };
    // A Supervisor cannot read full `users` profiles; `user_directory` keeps
    // the same role/isActive fields.
    final profiles = _firestore.collection(
        actor.role == UserRole.admin ? 'users' : 'user_directory');
    final docs =
        await Future.wait(people.keys.map((id) => profiles.doc(id).get()));
    for (final doc in docs) {
      if (!doc.exists ||
          doc.data()?['isActive'] != true ||
          doc.data()?['role'] != people[doc.id]!.value)
        throw StateError(
            'La selección de usuarios no es válida o contiene usuarios inactivos.');
    }
  }

  bool _sameIds(List<String> first, List<String> second) =>
      first.length == second.length && first.toSet().containsAll(second);
}

final projectRepositoryProvider = Provider<ProjectRepository>(
    (_) => FirestoreProjectRepository(FirebaseFirestore.instance));
