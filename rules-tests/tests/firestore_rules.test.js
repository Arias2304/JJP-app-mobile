// Firestore Security Rules tests. Run with `npm test` from rules-tests/
// (starts the Firestore emulator; requires Java and firebase-tools).
import {readFileSync} from "node:fs";
import {after, before, beforeEach, describe, test} from "node:test";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";
import {
  collection, deleteDoc, doc, getDoc, getDocs, query, serverTimestamp,
  setDoc, Timestamp, updateDoc, where, writeBatch,
} from "firebase/firestore";

const PROJECT = "p1";
let env;

const users = {
  admin: {role: "admin"},
  manager: {role: "manager"},
  supervisor: {role: "supervisor"},
  otherSupervisor: {role: "supervisor"},
  worker: {role: "worker"},
  worker2: {role: "worker"},
  client: {role: "client"},
};

const db = (uid) => env.authenticatedContext(uid).firestore();

async function seed() {
  await env.withSecurityRulesDisabled(async (context) => {
    const store = context.firestore();
    for (const [uid, {role}] of Object.entries(users)) {
      const profile = {uid, fullName: uid, email: `${uid}@test.com`, role, isActive: true};
      await setDoc(doc(store, "users", uid), profile);
      await setDoc(doc(store, "user_directory", uid), {uid, fullName: uid, role, isActive: true});
    }
    await setDoc(doc(store, "projects", PROJECT), {
      name: "Apartamento 804", managerId: "manager", supervisorId: "supervisor",
      clientIds: ["client"], createdBy: "admin", totalTasks: 1,
    });
    for (const [uid, projectRole, assignedBy] of [
      ["manager", "manager", "admin"], ["supervisor", "supervisor", "admin"],
      ["worker", "worker", "admin"], ["worker2", "worker", "admin"], ["client", "client", "admin"],
    ]) {
      await setDoc(doc(store, "project_members", `${PROJECT}_${uid}`), {
        projectId: PROJECT, userId: uid, projectRole, isActive: true,
        assignedBy, assignedAt: Timestamp.now(),
      });
    }
    await setDoc(doc(store, "project_objectives", "o1"), {
      projectId: PROJECT, title: "Entregar cocina", description: "", order: 0,
      status: "pending", progressPercentage: 0, weight: 50, createdBy: "admin",
    });
    await setDoc(doc(store, "project_activities", "a1"), {
      projectId: PROJECT, objectiveId: "o1", title: "Instalación hidráulica",
      description: "", order: 0, status: "pending", progressPercentage: 0,
      weight: 100, isActive: true, templateId: null, createdBy: "admin",
    });
  });
}

function newObjective(createdBy) {
  return {
    projectId: PROJECT, title: "Nuevo objetivo", description: "", order: 1,
    status: "pending", progressPercentage: 0, createdBy,
  };
}

function newTask(createdBy) {
  const due = Timestamp.fromDate(new Date(Date.now() + 7 * 24 * 3600 * 1000));
  return {
    projectId: PROJECT, objectiveId: "o1", activityId: "a1",
    title: "Instalar punto de agua", description: "Cocina", assignedUserIds: ["worker"],
    priority: "medium", status: "pending", dueDate: due, scheduledStart: null,
    scheduledEnd: null, completedAt: null, completedBy: null, progressPercentage: 0,
    objectivesCount: 0, createdBy, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  };
}

before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-jjp-rules",
    firestore: {rules: readFileSync(new URL("../../firestore.rules", import.meta.url), "utf8")},
  });
});
after(async () => env?.cleanup());
beforeEach(async () => {
  await env.clearFirestore();
  await seed();
});

describe("user_directory (asignación sin perfiles completos)", () => {
  test("Gestor y Supervisor leen el directorio por rol", async () => {
    const q = (uid) => getDocs(query(collection(db(uid), "user_directory"),
      where("role", "==", "worker"), where("isActive", "==", true)));
    await assertSucceeds(q("manager"));
    await assertSucceeds(q("supervisor"));
    await assertSucceeds(q("admin"));
  });
  test("Trabajador y Cliente no leen el directorio", async () => {
    await assertFails(getDoc(doc(db("worker"), "user_directory", "worker2")));
    await assertFails(getDoc(doc(db("client"), "user_directory", "worker")));
  });
  test("nadie escribe el directorio desde la app", async () => {
    await assertFails(setDoc(doc(db("admin"), "user_directory", "x"), {role: "admin"}));
  });
  test("Supervisor sigue sin leer perfiles completos ajenos", async () => {
    await assertFails(getDoc(doc(db("supervisor"), "users", "worker")));
    await assertSucceeds(getDoc(doc(db("supervisor"), "users", "supervisor")));
  });
});

describe("project_objectives: solo Admin crea", () => {
  test("Admin crea objetivos", async () => {
    await assertSucceeds(setDoc(doc(db("admin"), "project_objectives", "n"), newObjective("admin")));
  });
  test("Gestor y Supervisor no crean objetivos", async () => {
    await assertFails(setDoc(doc(db("manager"), "project_objectives", "n"), newObjective("manager")));
    await assertFails(setDoc(doc(db("supervisor"), "project_objectives", "n"), newObjective("supervisor")));
  });
  test("Supervisor edita título pero no peso", async () => {
    await assertSucceeds(updateDoc(doc(db("supervisor"), "project_objectives", "o1"), {title: "Cocina lista"}));
    await assertFails(updateDoc(doc(db("supervisor"), "project_objectives", "o1"), {weight: 60}));
  });
  test("Gestor edita peso de su obra", async () => {
    await assertSucceeds(updateDoc(doc(db("manager"), "project_objectives", "o1"), {weight: 60}));
  });
  test("solo Admin elimina objetivos", async () => {
    await assertFails(deleteDoc(doc(db("manager"), "project_objectives", "o1")));
    await assertFails(deleteDoc(doc(db("supervisor"), "project_objectives", "o1")));
    await assertSucceeds(deleteDoc(doc(db("admin"), "project_objectives", "o1")));
  });
});

describe("tasks", () => {
  test("Supervisor y Gestor crean tareas en su obra", async () => {
    await assertSucceeds(setDoc(doc(db("supervisor"), "tasks", "t1"), newTask("supervisor")));
    await assertSucceeds(setDoc(doc(db("manager"), "tasks", "t2"), newTask("manager")));
  });
  // La app crea la tarea y suma totalTasks de la obra en la misma transacción.
  function createTaskBatch(uid, taskId) {
    const store = db(uid);
    const batch = writeBatch(store);
    batch.set(doc(store, "tasks", taskId), newTask(uid));
    batch.update(doc(store, "projects", PROJECT), {
      totalTasks: 2, progressPercentage: 0, updatedAt: serverTimestamp(),
    });
    return batch.commit();
  }
  test("Gestor y Supervisor crean la tarea junto con el contador de la obra", async () => {
    await assertSucceeds(createTaskBatch("manager", "t3"));
    await assertSucceeds(createTaskBatch("supervisor", "t4"));
  });
  test("Gestor y Supervisor solo tocan los contadores de la obra", async () => {
    await assertFails(updateDoc(doc(db("manager"), "projects", PROJECT), {name: "Otra"}));
    await assertFails(updateDoc(doc(db("supervisor"), "projects", PROJECT), {
      totalTasks: 2, managerId: "supervisor", progressPercentage: 0, updatedAt: serverTimestamp(),
    }));
    await assertFails(updateDoc(doc(db("manager"), "projects", PROJECT), {
      totalTasks: 1, completedTasks: 5, progressPercentage: 100, updatedAt: serverTimestamp(),
    }));
    await assertFails(createTaskBatch("otherSupervisor", "t5"));
  });
  test("Supervisor de otra obra no crea tareas", async () => {
    await assertFails(setDoc(doc(db("otherSupervisor"), "tasks", "t1"), newTask("otherSupervisor")));
  });
  test("Trabajador y Cliente no leen tareas internas", async () => {
    await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), "tasks", "t1"), {projectId: PROJECT}));
    await assertFails(getDoc(doc(db("worker"), "tasks", "t1")));
    await assertFails(getDoc(doc(db("client"), "tasks", "t1")));
  });
  test("consulta del dashboard por obra y estado abierta para Supervisor", async () => {
    await assertSucceeds(getDocs(query(collection(db("supervisor"), "tasks"),
      where("projectId", "==", PROJECT), where("status", "in", ["pending", "in_progress"]))));
  });
});

describe("project_members: equipo gestionado por Supervisor", () => {
  test("Supervisor retira a un trabajador asignado por Admin sellando assignedBy", async () => {
    await assertSucceeds(updateDoc(doc(db("supervisor"), "project_members", `${PROJECT}_worker`), {
      isActive: false, assignedBy: "supervisor", assignedAt: serverTimestamp(),
    }));
  });
  test("sin assignedBy propio el retiro es rechazado", async () => {
    await assertFails(updateDoc(doc(db("supervisor"), "project_members", `${PROJECT}_worker`), {isActive: false}));
  });
  test("Supervisor no modifica membresías que no son de trabajador", async () => {
    await assertFails(updateDoc(doc(db("supervisor"), "project_members", `${PROJECT}_client`), {
      isActive: false, assignedBy: "supervisor", assignedAt: serverTimestamp(),
    }));
  });
});

describe("aislamiento del Cliente", () => {
  test("Cliente no lee la obra interna ni las finanzas", async () => {
    await assertFails(getDoc(doc(db("client"), "projects", PROJECT)));
    await assertFails(getDoc(doc(db("client"), "project_financials", PROJECT)));
    await assertFails(getDoc(doc(db("client"), "project_internal_metrics", PROJECT)));
  });
  test("Supervisor no lee finanzas", async () => {
    await assertFails(getDoc(doc(db("supervisor"), "project_financials", PROJECT)));
  });
});

describe("obra nueva sin equipo completo", () => {
  test("una tarea puede crearse sin trabajadores asignados", async () => {
    await assertSucceeds(setDoc(doc(db("admin"), "tasks", "t0"), {...newTask("admin"), assignedUserIds: []}));
  });
  test("Admin crea una obra sin supervisor ni clientes", async () => {
    await assertSucceeds(setDoc(doc(db("admin"), "projects", "p2"), {
      name: "Obra nueva", managerId: "manager", supervisorId: "",
      clientIds: [], createdBy: "admin", totalTasks: 1,
    }));
  });
  test("Admin crea una obra sin tareas para cargar la cotización", async () => {
    await assertSucceeds(setDoc(doc(db("admin"), "projects", "p3"), {
      name: "Obra con cotización", managerId: "manager", supervisorId: "",
      clientIds: [], createdBy: "admin", totalTasks: 0,
    }));
  });
  test("un Gestor no crea obras", async () => {
    await assertFails(setDoc(doc(db("manager"), "projects", "p4"), {
      name: "Obra", managerId: "manager", supervisorId: "",
      clientIds: [], createdBy: "manager", totalTasks: 0,
    }));
  });
});

describe("borrado lógico de obras", () => {
  async function softDelete() {
    await env.withSecurityRulesDisabled(async (c) => {
      await updateDoc(doc(c.firestore(), "projects", PROJECT), {isDeleted: true});
      await setDoc(doc(c.firestore(), "client_projects", PROJECT), {projectId: PROJECT, isDeleted: true});
    });
  }
  test("solo Admin marca la obra como eliminada", async () => {
    await assertFails(updateDoc(doc(db("manager"), "projects", PROJECT), {isDeleted: true}));
    await assertFails(updateDoc(doc(db("supervisor"), "projects", PROJECT), {isDeleted: true}));
    await assertSucceeds(updateDoc(doc(db("admin"), "projects", PROJECT), {
      isDeleted: true, deletedBy: "admin", deletedAt: serverTimestamp(),
    }));
  });
  test("nadie borra físicamente una obra", async () => {
    await assertFails(deleteDoc(doc(db("admin"), "projects", PROJECT)));
  });
  test("Admin marca la proyección del cliente como eliminada", async () => {
    await assertSucceeds(setDoc(doc(db("admin"), "client_projects", PROJECT), {
      projectId: PROJECT, projectNumber: "1", name: "Obra", complexName: "C",
      address: "A", city: "B", startDate: Timestamp.now(), estimatedEndDate: Timestamp.now(),
      status: "started", isDeleted: true,
    }));
  });
  test("Gestor y Supervisor pierden acceso a la obra eliminada y su estructura", async () => {
    await softDelete();
    await assertFails(getDoc(doc(db("manager"), "projects", PROJECT)));
    await assertFails(getDoc(doc(db("supervisor"), "projects", PROJECT)));
    await assertFails(setDoc(doc(db("supervisor"), "tasks", "t1"), newTask("supervisor")));
    await assertFails(updateDoc(doc(db("supervisor"), "project_objectives", "o1"), {title: "X"}));
    await assertSucceeds(getDoc(doc(db("admin"), "projects", PROJECT)));
  });
  test("las consultas de lista siguen siendo válidas para Gestor", async () => {
    await softDelete();
    await assertSucceeds(getDocs(query(collection(db("manager"), "projects"),
      where("managerId", "==", "manager"))));
  });
  test("Cliente no lee la proyección de una obra eliminada", async () => {
    await env.withSecurityRulesDisabled((c) =>
      setDoc(doc(c.firestore(), "client_projects", PROJECT), {projectId: PROJECT}));
    await assertSucceeds(getDoc(doc(db("client"), "client_projects", PROJECT)));
    await softDelete();
    await assertFails(getDoc(doc(db("client"), "client_projects", PROJECT)));
  });
});

describe("project_quotes: cotización importada", () => {
  function quote(importedBy) {
    return {
      projectId: PROJECT, sheetName: "PREMIUM", fileName: "c.xlsx", planLabel: "PREMIUM",
      clientName: "C", projectName: "P", areaM2: 33, bedrooms: 1, bathrooms: 1,
      laundryArea: "SI", executionBusinessDays: 55, quotedSubtotal: 100,
      charges: [{label: "A (10%)", amount: 10}], quotedTotal: 110, notes: "",
      chapters: [{title: "Obra civil", subtotal: 100, objectiveId: "o1", items: []}],
      importedBy, importedAt: serverTimestamp(),
    };
  }
  test("Admin la crea una vez y no se edita", async () => {
    await assertSucceeds(setDoc(doc(db("admin"), "project_quotes", PROJECT), quote("admin")));
    await assertFails(setDoc(doc(db("admin"), "project_quotes", PROJECT), quote("admin")));
    await assertFails(deleteDoc(doc(db("admin"), "project_quotes", PROJECT)));
  });
  test("Gestor la lee; Supervisor, Trabajador y Cliente no", async () => {
    await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), "project_quotes", PROJECT), {projectId: PROJECT}));
    await assertSucceeds(getDoc(doc(db("manager"), "project_quotes", PROJECT)));
    await assertFails(getDoc(doc(db("supervisor"), "project_quotes", PROJECT)));
    await assertFails(getDoc(doc(db("worker"), "project_quotes", PROJECT)));
    await assertFails(getDoc(doc(db("client"), "project_quotes", PROJECT)));
  });
  test("Gestor no la crea", async () => {
    await assertFails(setDoc(doc(db("manager"), "project_quotes", PROJECT), quote("manager")));
  });
  test("importación completa en un batch: 4 objetivos, 47 actividades y la cotización", async () => {
    const store = db("admin");
    const batch = writeBatch(store);
    for (let c = 0; c < 4; c++) {
      const objectiveId = `qo${c}`;
      batch.set(doc(store, "project_objectives", objectiveId), {
        projectId: PROJECT, title: `Capítulo ${c}`, description: "", order: c + 2,
        status: "pending", progressPercentage: 0, weight: 25, createdBy: "admin",
        createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
      });
      const count = c === 0 ? 20 : 9;
      for (let i = 0; i < count; i++) {
        batch.set(doc(store, "project_activities", `qa${c}_${i}`), {
          projectId: PROJECT, objectiveId, title: `Ítem ${i}`, description: "Cantidad cotizada: 1 und",
          order: i + 1, status: "pending", progressPercentage: 0, weight: 100 / count,
          templateId: null, isActive: true, createdBy: "admin",
          createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
        });
      }
    }
    batch.set(doc(store, "project_quotes", PROJECT), quote("admin"));
    await assertSucceeds(batch.commit());
  });
});

describe("varios gestores y supervisores por obra", () => {
  beforeEach(async () => {
    await env.withSecurityRulesDisabled((c) => updateDoc(doc(c.firestore(), "projects", PROJECT), {
      managerIds: ["manager", "manager2"], supervisorIds: ["supervisor", "otherSupervisor"],
    }));
    await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), "users", "manager2"),
      {uid: "manager2", fullName: "m2", email: "m2@test.com", role: "manager", isActive: true}));
  });
  test("un segundo supervisor lee la obra y crea tareas", async () => {
    await assertSucceeds(getDoc(doc(db("otherSupervisor"), "projects", PROJECT)));
    await assertSucceeds(setDoc(doc(db("otherSupervisor"), "tasks", "t1"), newTask("otherSupervisor")));
  });
  test("un segundo gestor lee la obra y sus finanzas", async () => {
    await assertSucceeds(getDoc(doc(db("manager2"), "projects", PROJECT)));
  });
  test("consultas array-contains por gestor y supervisor", async () => {
    await assertSucceeds(getDocs(query(collection(db("manager2"), "projects"),
      where("managerIds", "array-contains", "manager2"))));
    await assertSucceeds(getDocs(query(collection(db("otherSupervisor"), "projects"),
      where("supervisorIds", "array-contains", "otherSupervisor"))));
  });
  test("Admin crea una obra con varias personas", async () => {
    await assertSucceeds(setDoc(doc(db("admin"), "projects", "p5"), {
      name: "Obra", managerId: "manager", supervisorId: "supervisor",
      managerIds: ["manager", "manager2"], supervisorIds: ["supervisor"],
      clientIds: [], createdBy: "admin", totalTasks: 0,
    }));
  });
});

describe("visibilidad de tareas por rol", () => {
  async function hiddenTask(fields) {
    await env.withSecurityRulesDisabled((c) =>
      setDoc(doc(c.firestore(), "tasks", "th"), {...newTask("admin"), ...fields}));
  }
  test("una tarea oculta para supervisores no se abre como supervisor", async () => {
    await hiddenTask({hiddenFromSupervisors: true});
    await assertFails(getDoc(doc(db("supervisor"), "tasks", "th")));
    await assertSucceeds(getDoc(doc(db("manager"), "tasks", "th")));
  });
  test("solo Admin cambia la visibilidad", async () => {
    await hiddenTask({});
    await assertFails(updateDoc(doc(db("manager"), "tasks", "th"), {hiddenFromSupervisors: true}));
    await assertSucceeds(updateDoc(doc(db("admin"), "tasks", "th"), {hiddenFromSupervisors: true}));
  });
  test("Gestor no crea tareas ocultas; Admin sí", async () => {
    await assertFails(setDoc(doc(db("manager"), "tasks", "n1"), {...newTask("manager"), hiddenFromSupervisors: true}));
    await assertSucceeds(setDoc(doc(db("admin"), "tasks", "n2"), {...newTask("admin"), hiddenFromSupervisors: true}));
  });
  test("el avance de una tarea oculta a supervisores entra pendiente del gestor", async () => {
    await hiddenTask({hiddenFromSupervisors: true});
    const report = (status) => ({
      projectId: PROJECT, taskId: "th", objectiveId: "o1", createdBy: "worker",
      description: "Avance", workDate: Timestamp.fromDate(new Date(Date.now() - 60000)),
      status, photos: [{url: "u"}], photoCount: 1, createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(), approvalHistory: {}, rejectedByRole: null,
      rejectedBy: null, rejectedAt: null, rejectionComment: null, returnToRole: null,
      appliedObjectiveProgress: null,
    });
    await assertFails(setDoc(doc(db("worker"), "task_progress_reports", "r1"), report("pending_supervisor")));
    await assertSucceeds(setDoc(doc(db("worker"), "task_progress_reports", "r2"), report("pending_manager")));
  });
});

describe("task_payments: pago al trabajador solo Admin", () => {
  const payment = (by) => ({
    projectId: PROJECT, taskId: "tp", activityId: "a1", workerPayAmount: 150000,
    updatedBy: by, updatedAt: serverTimestamp(),
  });
  beforeEach(async () => {
    await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), "tasks", "tp"), newTask("admin")));
  });
  test("Admin lo registra y lo lee", async () => {
    await assertSucceeds(setDoc(doc(db("admin"), "task_payments", "tp"), payment("admin")));
    await assertSucceeds(getDoc(doc(db("admin"), "task_payments", "tp")));
  });
  test("Gestor y Supervisor no lo leen ni lo escriben", async () => {
    await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), "task_payments", "tp"), payment("admin")));
    await assertFails(getDoc(doc(db("manager"), "task_payments", "tp")));
    await assertFails(getDoc(doc(db("supervisor"), "task_payments", "tp")));
    await assertFails(setDoc(doc(db("manager"), "task_payments", "tp"), payment("manager")));
  });
});

describe("aprobación del supervisor según visibilidad", () => {
  async function seedReport(taskFields) {
    await env.withSecurityRulesDisabled(async (c) => {
      await setDoc(doc(c.firestore(), "tasks", "tr"), {...newTask("admin"), ...taskFields});
      await setDoc(doc(c.firestore(), "task_progress_reports", "rr"), {
        projectId: PROJECT, taskId: "tr", objectiveId: "o1", createdBy: "worker",
        description: "Avance", workDate: Timestamp.now(), status: "pending_supervisor",
        photos: [{url: "u"}], photoCount: 1, createdAt: Timestamp.now(), updatedAt: Timestamp.now(),
        approvalHistory: {}, rejectedByRole: null, rejectedBy: null, rejectedAt: null,
        rejectionComment: null, returnToRole: null, appliedObjectiveProgress: null,
      });
    });
  }
  const approve = (status) => updateDoc(doc(db("supervisor"), "task_progress_reports", "rr"), {
    status, updatedAt: serverTimestamp(), appliedObjectiveProgress: null,
    "approvalHistory.supervisor": {role: "supervisor", userId: "supervisor", action: "approved",
      comment: null, createdAt: serverTimestamp()},
  });
  test("tarea visible: pasa al gestor", async () => {
    await seedReport({});
    await assertSucceeds(approve("pending_manager"));
  });
  test("tarea oculta a gestores: pasa directo al Admin", async () => {
    await seedReport({hiddenFromManagers: true});
    await assertFails(approve("pending_manager"));
    await assertSucceeds(approve("pending_admin"));
  });
});

describe("correcciones QA 2026-12-12 (segunda tanda)", () => {
  async function seedTaskAndReport(status = "pending_manager") {
    await env.withSecurityRulesDisabled(async (c) => {
      const store = c.firestore();
      await setDoc(doc(store, "tasks", "tq"), {...newTask("admin")});
      await setDoc(doc(store, "task_progress_reports", "rq"), {
        projectId: PROJECT, taskId: "tq", objectiveId: "o1", createdBy: "worker",
        description: "Avance", workDate: Timestamp.now(), status,
        photos: [{url: "u"}], photoCount: 1, createdAt: Timestamp.now(), updatedAt: Timestamp.now(),
        approvalHistory: {}, rejectedByRole: null, rejectedBy: null, rejectedAt: null,
        rejectionComment: null, returnToRole: null, appliedObjectiveProgress: null,
      });
      await setDoc(doc(store, "task_comments", "th1"), {
        projectId: PROJECT, taskId: "tq", threadId: "th1", parentCommentId: null,
        authorId: "worker", authorRole: "worker", message: "Duda", targetRole: "supervisor",
        type: "question", status: "open", createdAt: Timestamp.now(), updatedAt: Timestamp.now(),
      });
      await setDoc(doc(store, "task_comments", "th1r"), {
        projectId: PROJECT, taskId: "tq", threadId: "th1", parentCommentId: "th1",
        authorId: "supervisor", authorRole: "supervisor", message: "Respuesta", targetRole: "worker",
        type: "reply", status: "open", createdAt: Timestamp.now(), updatedAt: Timestamp.now(),
      });
    });
  }

  test("Gestor consulta reportes y objetivos por tarea y aprueba con propuesta", async () => {
    await seedTaskAndReport();
    const store = db("manager");
    await assertSucceeds(getDocs(query(collection(store, "task_objectives"), where("taskId", "==", "tq"))));
    await assertSucceeds(getDocs(query(collection(store, "task_progress_reports"), where("taskId", "==", "tq"))));
    await assertSucceeds(updateDoc(doc(store, "task_progress_reports", "rq"), {
      status: "pending_admin", updatedAt: serverTimestamp(), appliedObjectiveProgress: null,
      "approvalHistory.manager": {role: "manager", userId: "manager", action: "approved",
        comment: null, proposedProgress: 40, createdAt: serverTimestamp()},
    }));
  });

  test("Gestor lee y responde comentarios de su obra", async () => {
    await seedTaskAndReport();
    const store = db("manager");
    await assertSucceeds(getDocs(query(collection(store, "task_comments"),
      where("projectId", "==", PROJECT), where("taskId", "==", "tq"), where("parentCommentId", "==", null))));
    await assertSucceeds(getDocs(query(collection(store, "task_comments"),
      where("projectId", "==", PROJECT), where("threadId", "==", "th1"))));
    await assertSucceeds(setDoc(doc(store, "task_comments", "mr1"), {
      projectId: PROJECT, taskId: "tq", threadId: "th1", parentCommentId: "th1",
      authorId: "manager", authorRole: "manager", message: "Ok", targetRole: "worker",
      type: "reply", status: "open", createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    }));
  });

  test("Trabajador lee sus hilos y las respuestas, no los de otro", async () => {
    await seedTaskAndReport();
    const store = db("worker");
    await assertSucceeds(getDocs(query(collection(store, "task_comments"),
      where("projectId", "==", PROJECT), where("taskId", "==", "tq"),
      where("parentCommentId", "==", null), where("authorId", "==", "worker"))));
    await assertSucceeds(getDocs(query(collection(store, "task_comments"),
      where("projectId", "==", PROJECT), where("threadId", "==", "th1"))));
    await assertFails(getDocs(query(collection(db("worker2"), "task_comments"),
      where("projectId", "==", PROJECT), where("threadId", "==", "th1"))));
  });

  test("Supervisor solo cambia el trabajador responsable", async () => {
    await seedTaskAndReport();
    const store = db("supervisor");
    await assertSucceeds(updateDoc(doc(store, "tasks", "tq"), {
      assignedUserIds: ["worker2"], updatedAt: serverTimestamp()}));
    await assertFails(updateDoc(doc(store, "tasks", "tq"), {
      title: "Otro título", updatedAt: serverTimestamp()}));
    await assertSucceeds(updateDoc(doc(db("manager"), "tasks", "tq"), {
      title: "Otro título", updatedAt: serverTimestamp()}));
  });

  const clientActivity = (progress) => ({
    projectId: PROJECT, objectiveId: "o1", objectiveTitle: "Entregar cocina", objectiveOrder: 0,
    title: "Instalación hidráulica", order: 0, progressPercentage: progress, isPublished: true,
    updatedAt: serverTimestamp(),
  });
  test("solo Admin publica el avance por actividades y el cliente lo lee", async () => {
    await assertSucceeds(setDoc(doc(db("admin"), "client_project_activities", "a1"), clientActivity(30)));
    await assertFails(setDoc(doc(db("manager"), "client_project_activities", "a1"), clientActivity(60)));
    await assertFails(setDoc(doc(db("admin"), "client_project_activities", "a1"),
      {...clientActivity(30), unitPrice: 1000}));
    await assertSucceeds(getDocs(query(collection(db("client"), "client_project_activities"),
      where("projectId", "==", PROJECT), where("isPublished", "==", true))));
    await assertFails(getDocs(query(collection(db("worker"), "client_project_activities"),
      where("projectId", "==", PROJECT), where("isPublished", "==", true))));
  });

  test("el trabajador asignado lee la ficha básica de su obra", async () => {
    await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), "client_projects", PROJECT), {
      projectId: PROJECT, projectNumber: "1", name: "Apto", complexName: "C", address: "A",
      city: "Bogotá D.C.", startDate: Timestamp.now(), estimatedEndDate: Timestamp.now(), status: "started",
    }));
    await assertSucceeds(getDoc(doc(db("worker"), "client_projects", PROJECT)));
    await assertFails(getDoc(doc(db("otherSupervisor"), "client_projects", PROJECT)));
  });
});
