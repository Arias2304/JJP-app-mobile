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
