// Siembra los emuladores locales de Firebase (proyecto demo-jjp-local) con
// cuentas de cada rol y una obra de prueba. Nunca toca el proyecto real:
// firebase-admin se conecta a los emuladores por las variables *_EMULATOR_HOST
// y el proyecto `demo-` no tiene recursos reales.
//
// Uso (con los emuladores corriendo, ver docs/emuladores.md):
//   node emulator/seed.mjs
import {createRequire} from "node:module";
import {existsSync, readFileSync, writeFileSync} from "node:fs";
import {randomBytes} from "node:crypto";

process.env.FIRESTORE_EMULATOR_HOST ??= "127.0.0.1:8085";
process.env.FIREBASE_AUTH_EMULATOR_HOST ??= "127.0.0.1:9099";
const PROJECT_ID = "demo-jjp-local";

// Reutiliza el firebase-admin que ya instala functions/.
const require = createRequire(new URL("../functions/package.json", import.meta.url));
const {initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore, FieldValue, Timestamp} = require("firebase-admin/firestore");

initializeApp({projectId: PROJECT_ID});
const auth = getAuth();
const db = getFirestore();

// Cuentas solo del emulador (no existen en Firebase real). El archivo es
// local (está en .gitignore); si no existe se crea con una contraseña nueva.
const accountsFile = new URL("./cuentas-emulador.json", import.meta.url);
if (!existsSync(accountsFile)) {
  const roles = [["admin", "admin", "Admin"], ["gestor", "manager", "Gestor"],
    ["supervisor", "supervisor", "Supervisor"], ["trabajador", "worker", "Trabajador"],
    ["cliente", "client", "Cliente"]];
  writeFileSync(accountsFile, JSON.stringify({
    _nota: "Cuentas SOLO del emulador local de Firebase (proyecto demo-jjp-local).",
    password: `Local-${randomBytes(4).toString("hex")}`,
    accounts: roles.map(([key, role, name]) => ({
      uid: `${key}-local`, email: `${key}@local.test`, fullName: `${name} Local`, role,
    })),
  }, null, 2));
}
const {password, accounts} = JSON.parse(readFileSync(accountsFile, "utf8"));

const now = FieldValue.serverTimestamp();
const day = 24 * 3600 * 1000;
const today = new Date(new Date().toDateString());

async function seedUsers() {
  for (const a of accounts) {
    try {
      await auth.createUser({uid: a.uid, email: a.email, password, displayName: a.fullName});
    } catch (error) {
      if (error.code !== "auth/uid-already-exists" && error.code !== "auth/email-already-exists") throw error;
      await auth.updateUser(a.uid, {password});
    }
    await db.doc(`users/${a.uid}`).set({
      uid: a.uid, fullName: a.fullName, email: a.email, role: a.role, isActive: true,
      createdAt: now, updatedAt: now, createdBy: "seed",
    });
    // La Function lo mantiene; se escribe también por si no corre.
    await db.doc(`user_directory/${a.uid}`).set({
      uid: a.uid, fullName: a.fullName, role: a.role, isActive: true, updatedAt: now,
    });
  }
}

const uid = (role) => accounts.find((a) => a.role === role).uid;

async function seedProject() {
  const id = "obra-local-1";
  const start = today;
  const end = new Date(today.getTime() + 42 * day);
  await db.doc(`projects/${id}`).set({
    projectNumber: "100", name: "Obra local de prueba", complexName: "Conjunto Emulador",
    address: "Calle 1 # 2-3", city: "Bogotá D.C.",
    startDate: Timestamp.fromDate(start), estimatedEndDate: Timestamp.fromDate(end),
    managerId: uid("manager"), supervisorId: uid("supervisor"),
    managerIds: [uid("manager")], supervisorIds: [uid("supervisor")],
    clientIds: [uid("client")], status: "started", coverPhotoUrl: null,
    totalTasks: 0, completedTasks: 0, progressPercentage: 0,
    executionBusinessDays: 30, createdBy: uid("admin"), createdAt: now, updatedAt: now,
  });
  await db.doc(`client_projects/${id}`).set({
    projectId: id, projectNumber: "100", name: "Obra local de prueba",
    complexName: "Conjunto Emulador", address: "Calle 1 # 2-3", city: "Bogotá D.C.",
    startDate: Timestamp.fromDate(start), estimatedEndDate: Timestamp.fromDate(end),
    status: "started",
  });
  for (const role of ["manager", "supervisor", "worker", "client"]) {
    const a = accounts.find((x) => x.role === role);
    await db.doc(`project_members/${id}_${a.uid}`).set({
      projectId: id, userId: a.uid, projectRole: role, isActive: true,
      assignedAt: now, assignedBy: uid("admin"),
    });
    await db.doc(`project_assignable_users/${id}_${a.uid}`).set({
      projectId: id, userId: a.uid, projectRole: role, isActive: true,
      displayName: a.fullName, updatedAt: now,
    });
  }
  // Estructura como la de una cotización: capítulos → objetivos, ítems → actividades.
  const structure = [
    {id: "obj-cocina", title: "Cocina", weight: 60, activities: [
      {id: "act-enchape", title: "Enchape de muros cocina", weight: 50},
      {id: "act-mueble", title: "Mueble alto y bajo", weight: 50},
    ]},
    {id: "obj-bano", title: "Baño", weight: 40, activities: [
      {id: "act-cielo", title: "Cielorraso en PVC + luminarias", weight: 100},
    ]},
  ];
  for (const [i, o] of structure.entries()) {
    await db.doc(`project_objectives/${o.id}`).set({
      projectId: id, title: o.title, description: "", order: i + 1, status: "pending",
      progressPercentage: 0, weight: o.weight, createdBy: uid("admin"),
      createdAt: now, updatedAt: now,
    });
    for (const [j, a] of o.activities.entries()) {
      await db.doc(`project_activities/${a.id}`).set({
        projectId: id, objectiveId: o.id, title: a.title, description: "",
        order: j + 1, status: "pending", progressPercentage: 0, weight: a.weight,
        templateId: null, isActive: true, createdBy: uid("admin"),
        createdAt: now, updatedAt: now,
      });
    }
  }
}

await seedUsers();
await seedProject();
console.log(`Siembra lista: ${accounts.length} cuentas y la obra "Obra local de prueba".`);
