const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require("@firebase/rules-unit-testing");
const { test, before, after, beforeEach } = require("node:test");
const fs = require("node:fs");

let testEnv;
const PROJECT_ID = process.env.GCP_PROJECT || "demo-no-project";
const ALICE_UID = "alice_adhd_123";
const BOB_UID = "bob_other_456";

const [emulatorHost, emulatorPortStr] = (
  process.env.FIRESTORE_EMULATOR_HOST || "127.0.0.1:8085"
).split(":");
const emulatorPort = parseInt(emulatorPortStr, 10);

function pastTimestamp(msAgo = 2000) {
  return new Date(Date.now() - msAgo);
}

function validProfilePayload(uid, ts = pastTimestamp()) {
  return {
    userId: uid,
    displayName: "Alice",
    monthlyIncomeCents: 240000,
    sparkTokens: 25,
    totalTokensEarned: 25,
    totalImpulseSavedCents: 0,
    activeAnimation: "STARBURST",
    unlockedAnimations: ["STARBURST"],
    lowStimMode: false,
    focusMode: false,
    defaultCoolingHours: 24,
    createdAt: ts,
    updatedAt: ts,
  };
}

before(async () => {
  const rules = fs.readFileSync("./firestore.rules", "utf8");
  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      rules,
      host: emulatorHost,
      port: emulatorPort,
    },
  });
});

after(async () => {
  if (testEnv) {
    await testEnv.cleanup();
  }
});

beforeEach(async () => {
  if (testEnv) {
    await testEnv.clearFirestore();
  }
});

test("Unauthenticated users cannot read or write any user data", async () => {
  const unauthDb = testEnv.unauthenticatedContext().firestore();
  await assertFails(unauthDb.collection("users").doc(ALICE_UID).get());
  await assertFails(
    unauthDb.collection("users").doc(ALICE_UID).set(validProfilePayload(ALICE_UID))
  );
  await assertFails(
    unauthDb.collection("users").doc(ALICE_UID).collection("transactions").get()
  );
});

test("UserProfile: owner can create, update preferences, award tokens, unlock animations; cross-user & ghost fields denied", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const bobDb = testEnv.authenticatedContext(BOB_UID).firestore();
  const created = pastTimestamp(10000);

  await assertSucceeds(
    aliceDb.collection("users").doc(ALICE_UID).set(validProfilePayload(ALICE_UID, created))
  );

  // Update preferences (including calm palette, dyslexia spacing, haptics, payday, fresh start, overview toggles)
  await assertSucceeds(
    aliceDb.collection("users").doc(ALICE_UID).update({
      lowStimMode: true,
      focusMode: true,
      defaultCoolingHours: 48,
      calmPalette: "MIST",
      dyslexiaSpacing: true,
      textScaleLevel: 2,
      hapticsEnabled: false,
      onboardingCompleted: true,
      freshStartMillis: Date.now() - 1000,
      paydayCadence: "VARIABLE",
      showLoggingStrip: true,
      showImpulseCard: false,
      showSnapshotTrio: true,
      showRecentMoments: false,
      updatedAt: pastTimestamp(1000),
    })
  );

  // Actual income baseline is optional and separate from the legacy monthly-plan field.
  await assertSucceeds(aliceDb.collection("users").doc(ALICE_UID).update({
    incomeBaselineMonthlyCents: 310025, updatedAt: pastTimestamp(950),
  }));
  await assertFails(aliceDb.collection("users").doc(ALICE_UID).update({
    incomeBaselineMonthlyCents: -1, updatedAt: pastTimestamp(940),
  }));
  await assertFails(aliceDb.collection("users").doc(ALICE_UID).update({
    incomeBaselineMonthlyCents: "3100", updatedAt: pastTimestamp(930),
  }));

  // Canadian province is optional, owner-set, and never an arbitrary value.
  await assertSucceeds(aliceDb.collection("users").doc(ALICE_UID).update({
    canadianProvinceCode: "QC", updatedAt: pastTimestamp(900),
  }));
  await assertFails(aliceDb.collection("users").doc(ALICE_UID).update({
    canadianProvinceCode: "NY", updatedAt: pastTimestamp(900),
  }));
  await assertFails(bobDb.collection("users").doc(ALICE_UID).update({
    canadianProvinceCode: "ON", updatedAt: pastTimestamp(900),
  }));
  await assertSucceeds(aliceDb.collection("users").doc(ALICE_UID).update({
    canadianProvinceCode: "", updatedAt: pastTimestamp(900),
  }));

  // Invalid calmPalette & textScaleLevel denied
  await assertFails(
    aliceDb.collection("users").doc(ALICE_UID).update({
      calmPalette: "NEON_FLASH",
      updatedAt: pastTimestamp(900),
    })
  );
  await assertFails(
    aliceDb.collection("users").doc(ALICE_UID).update({
      textScaleLevel: 5,
      updatedAt: pastTimestamp(900),
    })
  );

  // Award Spark Tokens & impulse savings
  await assertSucceeds(
    aliceDb.collection("users").doc(ALICE_UID).update({
      sparkTokens: 85,
      totalTokensEarned: 85,
      totalImpulseSavedCents: 6450,
      updatedAt: pastTimestamp(500),
    })
  );

  // Unlock & equip animation
  await assertSucceeds(
    aliceDb.collection("users").doc(ALICE_UID).update({
      sparkTokens: 45,
      activeAnimation: "LEAF_SHOWER",
      unlockedAnimations: ["STARBURST", "LEAF_SHOWER"],
      updatedAt: pastTimestamp(200),
    })
  );

  // Shadow update (ghost field) denied
  await assertFails(
    aliceDb.collection("users").doc(ALICE_UID).update({
      isAdmin: true,
      updatedAt: pastTimestamp(100),
    })
  );

  // Immutable createdAt mutation denied
  await assertFails(
    aliceDb.collection("users").doc(ALICE_UID).update({
      createdAt: pastTimestamp(100),
      updatedAt: pastTimestamp(100),
    })
  );

  // Cross-user read & write denied
  await assertFails(bobDb.collection("users").doc(ALICE_UID).get());
  await assertFails(
    bobDb.collection("users").doc(ALICE_UID).update({
      focusMode: false,
      updatedAt: pastTimestamp(100),
    })
  );
});

test("Budgets & Transactions: owner CRUD & list queries succeed; invalid payloads & extra @DocumentId 'id' denied", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const bobDb = testEnv.authenticatedContext(BOB_UID).firestore();
  const created = pastTimestamp(5000);

  // Budget create & update
  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("budgets")
      .doc("b_food")
      .set({
        userId: ALICE_UID,
        name: "Groceries & Food",
        iconKey: "groceries",
        colorKey: "honey",
        monthlyLimitCents: 45000,
        createdAt: created,
        updatedAt: created,
      })
  );

  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("budgets")
      .doc("b_food")
      .update({
        monthlyLimitCents: 50000,
        updatedAt: pastTimestamp(1000),
      })
  );

  // Transaction create (omitting optional note mirrors Kotlin filterValues)
  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("transactions")
      .doc("tx_1")
      .set({
        userId: ALICE_UID,
        title: "Matcha latte",
        amountCents: 650,
        categoryId: "b_food",
        categoryName: "Groceries & Food",
        moodTag: "TREAT",
        occurredAtMillis: Date.now() - 2000,
        createdAt: created,
        updatedAt: created,
      })
  );

  // List queries succeed for owner, fail for Bob
  await assertSucceeds(
    aliceDb.collection("users").doc(ALICE_UID).collection("budgets").get()
  );
  await assertSucceeds(
    aliceDb.collection("users").doc(ALICE_UID).collection("transactions").get()
  );
  await assertFails(
    bobDb.collection("users").doc(ALICE_UID).collection("transactions").get()
  );

  // Reject extra 'id' field & future timestamp
  await assertFails(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("transactions")
      .doc("tx_bad")
      .set({
        id: "tx_bad",
        userId: ALICE_UID,
        title: "Bad payload",
        amountCents: 1000,
        categoryId: "b_food",
        categoryName: "Groceries & Food",
        moodTag: "PLANNED",
        occurredAtMillis: Date.now() - 1000,
        createdAt: created,
        updatedAt: created,
      })
  );

  await assertFails(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("transactions")
      .doc("tx_future")
      .set({
        userId: ALICE_UID,
        title: "Future tampered",
        amountCents: 1000,
        categoryId: "b_food",
        categoryName: "Groceries & Food",
        moodTag: "PLANNED",
        occurredAtMillis: Date.now(),
        createdAt: new Date(Date.now() + 60000),
        updatedAt: new Date(Date.now() + 60000),
      })
  );

  // Exact-cent schema rejects fractional monetary values even when numerically positive.
  await assertFails(
    aliceDb.collection("users").doc(ALICE_UID).collection("budgets").doc("b_fractional").set({
      userId: ALICE_UID,
      name: "Fractional",
      iconKey: "groceries",
      colorKey: "honey",
      monthlyLimitCents: 450.5,
      createdAt: created,
      updatedAt: created,
    })
  );
  await assertFails(
    aliceDb.collection("users").doc(ALICE_UID).collection("transactions").doc("tx_fractional").set({
      userId: ALICE_UID,
      title: "Fractional",
      amountCents: 6.5,
      categoryId: "b_food",
      categoryName: "Groceries & Food",
      moodTag: "TREAT",
      occurredAtMillis: Date.now() - 2000,
      createdAt: created,
      updatedAt: created,
    })
  );
});

test("SavingsGoals & Debts: owner milestone and payment updates succeed; invalid bounds denied", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const created = pastTimestamp(5000);

  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("savingsGoals")
      .doc("goal_1")
      .set({
        userId: ALICE_UID,
        name: "Calm Cushion",
        iconKey: "savings",
        targetAmountCents: 50000,
        currentAmountCents: 10000,
        highestMilestonePct: 0,
        createdAt: created,
        updatedAt: created,
      })
  );

  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("savingsGoals")
      .doc("goal_1")
      .update({
        currentAmountCents: 15000,
        highestMilestonePct: 25,
        updatedAt: pastTimestamp(1000),
      })
  );

  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("debts")
      .doc("debt_1")
      .set({
        userId: ALICE_UID,
        name: "Starter Card",
        originalBalanceCents: 80000,
        currentBalanceCents: 40000,
        aprBasisPoints: 1999,
        minimumPaymentCents: 3500,
        dueDayOfMonth: 18,
        paidOff: false,
        createdAt: created,
        updatedAt: created,
      })
  );

  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("debts")
      .doc("debt_1")
      .update({
        currentBalanceCents: 0,
        paidOff: true,
        updatedAt: pastTimestamp(500),
      })
  );

  // Invalid milestone value rejected
  await assertFails(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("savingsGoals")
      .doc("goal_1")
      .update({
        currentAmountCents: 20000,
        highestMilestonePct: 33,
        updatedAt: pastTimestamp(200),
      })
  );
});

test("ImpulseItems: create with 3 reasons, extend cooling, resolve terminal state, and enforce terminal locking", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const created = pastTimestamp(5000);
  const started = Date.now() - 5000;
  const unlockAt = started + 24 * 3600000;

  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("impulseItems")
      .doc("imp_1")
      .set({
        userId: ALICE_UID,
        itemName: "Mechanical Keyboard",
        estimatedPriceCents: 12900,
        categoryName: "Fun & Dopamine",
        reasonOne: "Tactile click helps me focus",
        reasonTwo: "Current keyboard is worn",
        reasonThree: "Would make desk feel cozy",
        coolingHours: 24,
        startedAtMillis: started,
        unlockAtMillis: unlockAt,
        status: "COOLING",
        createdAt: created,
        updatedAt: created,
      })
  );

  // Extend timer while cooling succeeds
  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("impulseItems")
      .doc("imp_1")
      .update({
        coolingHours: 48,
        unlockAtMillis: unlockAt + 24 * 3600000,
        updatedAt: pastTimestamp(2000),
      })
  );

  // Resolve as RESISTED succeeds
  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("impulseItems")
      .doc("imp_1")
      .update({
        status: "RESISTED",
        updatedAt: pastTimestamp(1000),
      })
  );

  // Terminal state locking: cannot mutate once RESISTED
  await assertFails(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("impulseItems")
      .doc("imp_1")
      .update({
        status: "PURCHASED",
        updatedAt: pastTimestamp(500),
      })
  );

  // Missing reason fails
  await assertFails(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("impulseItems")
      .doc("imp_2")
      .set({
        userId: ALICE_UID,
        itemName: "Sneakers",
        estimatedPriceCents: 9500,
        categoryName: "Fun & Dopamine",
        reasonOne: "Cute",
        reasonTwo: "On sale",
        reasonThree: "",
        coolingHours: 24,
        startedAtMillis: started,
        unlockAtMillis: unlockAt,
        status: "COOLING",
        createdAt: created,
        updatedAt: created,
      })
  );
});

test("SubscriptionReminders: owner can create, mark handled, and list; cross-user and invalid dueDay denied", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const bobDb = testEnv.authenticatedContext(BOB_UID).firestore();
  const created = pastTimestamp(5000);

  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("reminders")
      .doc("rem_1")
      .set({
        userId: ALICE_UID,
        name: "Streaming Free Trial",
        amountCents: 1599,
        dueDayOfMonth: 22,
        isFreeTrial: true,
        trialEndMillis: Date.now() + 3 * 86400000,
        handled: false,
        createdAt: created,
        updatedAt: created,
      })
  );

  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("reminders")
      .doc("rem_1")
      .update({
        handled: true,
        updatedAt: pastTimestamp(500),
      })
  );

  await assertSucceeds(
    aliceDb.collection("users").doc(ALICE_UID).collection("reminders").get()
  );

  await assertFails(
    bobDb.collection("users").doc(ALICE_UID).collection("reminders").get()
  );

  await assertFails(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("reminders")
      .doc("rem_bad")
      .set({
        userId: ALICE_UID,
        name: "Bad Day",
        amountCents: 1000,
        dueDayOfMonth: 45,
        isFreeTrial: false,
        trialEndMillis: 0,
        handled: false,
        createdAt: created,
        updatedAt: created,
      })
  );
});

test("CoachMessages: owner can save turns, confirm action card, list, and clear; cross-user & bad actionType denied", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const bobDb = testEnv.authenticatedContext(BOB_UID).firestore();
  const created = pastTimestamp(5000);

  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("coachMessages")
      .doc("msg_1")
      .set({
        userId: ALICE_UID,
        isUser: false,
        text: "That iced matcha easily fits your Safe-to-Spend today!",
        actionType: "LOG_SPEND",
        actionTitle: "Iced Matcha",
        actionAmountCents: 650,
        actionCategory: "Groceries & Food",
        actionExecuted: false,
        sentAtMillis: Date.now() - 2000,
        createdAt: created,
        updatedAt: created,
      })
  );

  // Mark action executed
  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("coachMessages")
      .doc("msg_1")
      .update({
        actionExecuted: true,
        updatedAt: pastTimestamp(500),
      })
  );

  // Consumed actions cannot be re-opened or confirmed twice by a stale client.
  const consumed = aliceDb.collection("users").doc(ALICE_UID).collection("coachMessages").doc("msg_1");
  await assertFails(consumed.update({ actionExecuted: false, updatedAt: pastTimestamp(300) }));
  await assertFails(consumed.update({ actionExecuted: true, updatedAt: pastTimestamp(300) }));

  // List & delete succeed for owner
  await assertSucceeds(
    aliceDb.collection("users").doc(ALICE_UID).collection("coachMessages").get()
  );

  // Cross-user access denied
  await assertFails(
    bobDb.collection("users").doc(ALICE_UID).collection("coachMessages").get()
  );

  // Invalid actionType denied
  await assertFails(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("coachMessages")
      .doc("msg_bad")
      .set({
        userId: ALICE_UID,
        isUser: false,
        text: "Bad action",
        actionType: "DELETE_EVERYTHING",
        actionExecuted: false,
        sentAtMillis: Date.now() - 1000,
        createdAt: created,
        updatedAt: created,
      })
  );

  // Owner can clear message
  await assertSucceeds(
    aliceDb.collection("users").doc(ALICE_UID).collection("coachMessages").doc("msg_1").delete()
  );
});



test("Registered finance: validated, owner-only account activity and room checks", async () => {
  const alice = testEnv.authenticatedContext(ALICE_UID).firestore();
  const bob = testEnv.authenticatedContext(BOB_UID).firestore();
  const anon = testEnv.unauthenticatedContext().firestore();
  const ledger = db => db.collection("users").doc(ALICE_UID).collection("registeredFinance");
  const account = { recordType: "account", type: "FHSA", name: "Home savings" };
  const room = { recordType: "room", type: "FHSA", amountCents: 800000, asOf: "2026-01-01" };
  const entry = { recordType: "entry", accountId: "home", type: "FHSA", kind: "RRSP_TO_FHSA_TRANSFER", amountCents: 150000, date: "2026-03-15" };

  await assertSucceeds(ledger(alice).doc("home").set(account));
  await assertSucceeds(ledger(alice).doc("room_FHSA").set(room));
  await assertSucceeds(ledger(alice).doc("transfer").set(entry));
  await assertSucceeds(ledger(alice).get());
  await assertFails(ledger(bob).get());
  await assertFails(ledger(anon).doc("room_FHSA").get());
  await assertFails(ledger(bob).doc("room_FHSA").set(room));
  await assertFails(ledger(bob).doc("transfer").delete());
  await assertFails(ledger(alice).doc("wrong_type").set({ ...account, type: "401K" }));
  await assertFails(ledger(alice).doc("sensitive").set({ ...account, sin: "123" }));
  await assertFails(ledger(alice).doc("no_account").set({ ...entry, accountId: "missing" }));
  await assertFails(ledger(alice).doc("wrong_plan").set({ ...entry, type: "TFSA" }));
  await assertFails(ledger(alice).doc("wrong_amount").set({ ...entry, amountCents: 1.25 }));
  await assertFails(ledger(alice).doc("negative").set({ ...entry, amountCents: -1 }));
  await assertFails(ledger(alice).doc("bad_date").set({ ...entry, date: "2026-99-99" }));
  await assertFails(ledger(alice).doc("some_other_room").set(room));
  await assertFails(ledger(alice).doc("room_FHSA").update({ amountCents: -100 }));
  await assertFails(ledger(alice).doc("transfer").update({ amountCents: 1 }));
  await assertSucceeds(ledger(alice).doc("room_FHSA").update({ amountCents: 650000 }));
  await assertSucceeds(ledger(alice).doc("transfer").delete());
  await assertSucceeds(ledger(alice).doc("room_FHSA").delete());
  await assertSucceeds(ledger(alice).doc("home").delete());
});

test("Personal home and reward preferences: legacy profiles migrate on owner choice only", async () => {
  const alice = testEnv.authenticatedContext(ALICE_UID).firestore().collection("users").doc(ALICE_UID);
  const bob = testEnv.authenticatedContext(BOB_UID).firestore().collection("users").doc(ALICE_UID);
  await assertSucceeds(alice.set(validProfilePayload(ALICE_UID)));
  await assertSucceeds(alice.update({ focusMode: true, personalHomeMode: "FOCUS", showRewardFeedback: false, updatedAt: pastTimestamp(1000) }));
  await assertSucceeds(alice.update({ focusMode: false, personalHomeMode: "DETAIL", showRewardFeedback: true, updatedAt: pastTimestamp(900) }));
  await assertFails(alice.update({ personalHomeMode: "INVALID", updatedAt: pastTimestamp(800) }));
  await assertFails(alice.update({ showRewardFeedback: "true", updatedAt: pastTimestamp(800) }));
  await assertFails(bob.update({ personalHomeMode: "FOCUS", updatedAt: pastTimestamp(800) }));
});

test("Payday plan: owner-only current document, exact cents, dated scope and changing version", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const bobDb = testEnv.authenticatedContext(BOB_UID).firestore();
  const noAuth = testEnv.unauthenticatedContext().firestore();
  const ref = aliceDb.collection("users").doc(ALICE_UID).collection("paydayPlans").doc("current");
  const bob = bobDb.collection("users").doc(ALICE_UID).collection("paydayPlans").doc("current");
  const guest = noAuth.collection("users").doc(ALICE_UID).collection("paydayPlans").doc("current");
  const valid = {
    startDay: 20806, throughDay: 20820, cashCents: 100000,
    billsCents: 50000, debtCents: 10000, essentialsCents: 15000, taxCents: 0, bufferCents: 10000,
    savingsCents: 0, tfsaCents: 5000, fhsaCents: 0, rrspCents: 0, otherInvestmentsCents: 0,
    revision: 1, editToken: "1234567890abcdef1234567890abcdef"
  };
  await assertFails(guest.set(valid));
  await assertFails(bob.set(valid));
  await assertFails(ref.set({...valid, cashCents: 12.5}));
  await assertFails(ref.set({...valid, billsCents: -1}));
  await assertFails(ref.set({...valid, throughDay: valid.startDay + 63}));
  await assertFails(ref.set({...valid, bankCredential: "no"}));
  await assertFails(aliceDb.collection("users").doc(ALICE_UID).collection("paydayPlans").doc("arbitrary").set(valid));
  await assertSucceeds(ref.set(valid));
  await assertSucceeds(ref.get());
  await assertFails(bob.get());
  await assertFails(guest.get());
  await assertFails(aliceDb.collection("users").doc(ALICE_UID).collection("paydayPlans").get());
  await assertFails(ref.update({cashCents: 150000}));
  await assertFails(ref.update({revision: 2, cashCents: 150000}));
  await assertSucceeds(ref.update({revision: 2, editToken: "abcdef1234567890abcdef1234567890", cashCents: 150000}));
  await assertFails(bob.delete());
  await assertSucceeds(ref.delete());
});

test("Bill handling: reminder and optional expense can commit together, invalid expense aborts batch", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const user = aliceDb.collection("users").doc(ALICE_UID);
  const reminder = user.collection("reminders").doc("atomic_bill");
  const expense = user.collection("transactions").doc("atomic_payment");
  const whenCreated = pastTimestamp(2000);
  await assertSucceeds(reminder.set({
    userId: ALICE_UID, name: "Phone", amountCents: 5000, dueDayOfMonth: 10,
    isFreeTrial: false, trialEndMillis: 0, handled: false, lastHandledMonthKey: "",
    createdAt: whenCreated, updatedAt: whenCreated
  }));
  const update = {handled: true, lastHandledMonthKey: "2026-12", updatedAt: pastTimestamp(1000)};
  const entry = {
    userId: ALICE_UID, title: "Phone", amountCents: 5000, categoryId: "general",
    categoryName: "Essentials & Bills", moodTag: "ESSENTIAL", occurredAtMillis: Date.now() - 1000,
    entryType: "EXPENSE", isPreTaxIncome: false, isTaxDeductible: false,
    note: "Payment recorded from bill reminder", createdAt: whenCreated, updatedAt: whenCreated
  };
  const rejected = aliceDb.batch();
  rejected.update(reminder, update);
  rejected.set(expense, {...entry, amountCents: -1});
  await assertFails(rejected.commit());
  const assert = require("node:assert/strict");
  assert.equal((await reminder.get()).data().handled, false);
  assert.equal((await expense.get()).exists, false);
  const accepted = aliceDb.batch();
  accepted.update(reminder, update);
  accepted.set(expense, entry);
  await assertSucceeds(accepted.commit());
  assert.equal((await reminder.get()).data().handled, true);
  assert.equal((await expense.get()).data().amountCents, 5000);
});

test("Forecast assumptions: ownership, exact cents, schema, revision and deletion", async () => {
  const alice = testEnv.authenticatedContext(ALICE_UID).firestore();
  const bob = testEnv.authenticatedContext(BOB_UID).firestore();
  const guest = testEnv.unauthenticatedContext().firestore();
  const path = db => db.collection("users").doc(ALICE_UID).collection("plannedEvents");
  const ref = path(alice).doc("planned_rent");
  const ts = pastTimestamp();
  const valid = {
    userId: ALICE_UID, title: "Rent", dateDay: 20807, kind: "EXPENSE",
    amountCents: 120000, reviewed: false, revision: 1, editToken: "a".repeat(32),
    createdAt: ts, updatedAt: ts
  };
  await assertFails(path(bob).doc("planned_rent").set(valid));
  await assertFails(path(guest).doc("planned_rent").set(valid));
  for (const invalid of [
    {userId: BOB_UID}, {kind: "TRANSFER"}, {amountCents: 12.5}, {amountCents: 0},
    {amountCents: 1000000001}, {dateDay: 10956}, {dateDay: 47847},
    {reviewed: "false"}, {revision: 2}, {editToken: "bad"}, {title: ""}, {bankAccount: "no"}
  ]) {
    await assertFails(ref.set({...valid, ...invalid}));
  }
  await assertSucceeds(ref.set(valid));
  await assertSucceeds(path(alice).get());
  await assertFails(path(bob).get());
  await assertFails(path(guest).doc("planned_rent").get());
  await assertFails(ref.update({reviewed: true}));
  await assertFails(ref.update({reviewed: true, revision: 2}));
  await assertFails(ref.update({reviewed: true, revision: 3, editToken: "b".repeat(32)}));
  await assertFails(ref.update({revision: 2, editToken: "b".repeat(32), createdAt: pastTimestamp(5000)}));
  await assertSucceeds(ref.update({reviewed: true, revision: 2, editToken: "b".repeat(32), updatedAt: pastTimestamp(500)}));
  await assertFails(path(bob).doc("planned_rent").delete());
  await assertSucceeds(ref.delete());
});

test("Coach expense: parallel confirmations consume one action and create one expense", async () => {
  const alice = testEnv.authenticatedContext(ALICE_UID).firestore();
  const user = alice.collection("users").doc(ALICE_UID);
  const message = user.collection("coachMessages").doc("atomic_coach");
  const expense = user.collection("transactions").doc("coach_atomic_coach");
  const created = pastTimestamp(2000);
  await assertSucceeds(user.set(validProfilePayload(ALICE_UID, created)));
  await assertSucceeds(message.set({
    userId: ALICE_UID, isUser: false, text: "Confirm this expense.",
    actionType: "LOG_SPEND", actionTitle: "Coffee", actionAmountCents: 650,
    actionCategory: "Food", actionExecuted: false,
    sentAtMillis: Date.now() - 1000, createdAt: created, updatedAt: created
  }));
  const payload = {
    userId: ALICE_UID, title: "Coffee", amountCents: 650, categoryId: "general",
    categoryName: "Food", moodTag: "PLANNED", occurredAtMillis: Date.now() - 1000,
    entryType: "EXPENSE", isPreTaxIncome: false, isTaxDeductible: false,
    note: "Logged from Calm Money Coach", createdAt: created, updatedAt: created
  };
  const confirm = (amount) => alice.runTransaction(async tx => {
    const current = await tx.get(message);
    const profile = await tx.get(user);
    if (current.data().actionExecuted) return false;
    tx.set(expense, {...payload, amountCents: amount});
    tx.update(user, {sparkTokens: profile.data().sparkTokens + 15,
      totalTokensEarned: profile.data().totalTokensEarned + 15, updatedAt: pastTimestamp(500)});
    tx.update(message, {actionExecuted: true, updatedAt: pastTimestamp(500)});
    return true;
  });
  await assertFails(confirm(-1));
  const assert = require("node:assert/strict");
  assert.equal((await message.get()).data().actionExecuted, false);
  assert.equal((await expense.get()).exists, false);
  assert.equal((await user.get()).data().sparkTokens, 25);
  const results = await Promise.allSettled([confirm(650), confirm(650)]);
  assert.equal(results.filter(r => r.status === "fulfilled" && r.value === true).length, 1);
  assert.equal(results.filter(r =>
    r.status === "rejected" && r.reason?.code !== "permission-denied"
  ).length, 0);
  assert.equal((await expense.get()).data().amountCents, 650);
  assert.equal((await message.get()).data().actionExecuted, true);
  assert.equal((await user.get()).data().sparkTokens, 40);
  assert.equal((await user.get()).data().totalTokensEarned, 40);
});

test("Coach reviewed balance changes: one confirmation, stale review rejected, and invalid writes roll back", async () => {
  const assert = require("node:assert/strict");
  const alice = testEnv.authenticatedContext(ALICE_UID).firestore();
  const user = alice.collection("users").doc(ALICE_UID);
  const created = pastTimestamp(2000);
  const updated = pastTimestamp(500);
  const bucket = user.collection("budgets").doc("food");
  const savings = user.collection("savingsGoals").doc("goal");
  await assertSucceeds(user.set(validProfilePayload(ALICE_UID, created)));
  await assertSucceeds(bucket.set({
    userId: ALICE_UID, name: "Food", iconKey: "food", colorKey: "green",
    monthlyLimitCents: 30000, createdAt: created, updatedAt: created
  }));
  await assertSucceeds(savings.set({
    userId: ALICE_UID, name: "Trip", iconKey: "travel", targetAmountCents: 40000,
    currentAmountCents: 2000, highestMilestonePct: 0, createdAt: created, updatedAt: created
  }));
  for (const {type, target, field, before, after, bad} of [
    {type:"UPDATE_BUCKET_LIMIT", target:bucket, field:"monthlyLimitCents", before:30000, after:35025, bad:-1},
    {type:"SAVINGS_DEPOSIT", target:savings, field:"currentAmountCents", before:2000, after:3025, bad:-2},
    {type:"UPDATE_MONTHLY_BUDGET", target:user, field:"monthlyIncomeCents", before:240000, after:250025, bad:-1}
  ]) {
    const card = user.collection("coachMessages").doc(type);
    await assertSucceeds(card.set({
      userId: ALICE_UID, isUser: false, text: "Review this amount.", actionType:type,
      actionTitle:"Review", actionAmountCents:1025, actionCategory:"Food", actionExecuted:false,
      sentAtMillis:Date.now()-1000, createdAt:created, updatedAt:created
    }));
    const confirm = (expected, next) => alice.runTransaction(async tx => {
      const current = await tx.get(card);
      const live = await tx.get(target);
      if (current.data().actionExecuted || live.data()[field] !== expected) return false;
      tx.update(target, {[field]:next, updatedAt:updated});
      tx.update(card, {actionExecuted:true, updatedAt:updated});
      return true;
    });
    assert.equal(await confirm(before + 1, after), false);
    await assertFails(confirm(before, bad));
    assert.equal((await card.get()).data().actionExecuted, false);
    assert.equal((await target.get()).data()[field], before);
    const results = await Promise.allSettled([confirm(before, after), confirm(before, after)]);
    assert.equal(results.filter(r => r.status === "fulfilled" && r.value === true).length, 1);
    assert.equal(results.filter(r =>
      r.status === "rejected" && r.reason?.code !== "permission-denied"
    ).length, 0);
    assert.equal((await target.get()).data()[field], after);
    // Undo compares the exact reviewed after-value and doesn't reopen the original card.
    await alice.runTransaction(async tx => {
      const live = await tx.get(target);
      assert.equal(live.data()[field], after);
      tx.update(target, {[field]:before, updatedAt:updated});
    });
    assert.equal((await card.get()).data().actionExecuted, true);
    assert.equal((await target.get()).data()[field], before);
  }
});

test("Coach reviewed impulse pause: one card and one valid cooling record", async () => {
  const assert = require("node:assert/strict");
  const alice = testEnv.authenticatedContext(ALICE_UID).firestore();
  const user = alice.collection("users").doc(ALICE_UID);
  const card = user.collection("coachMessages").doc("pause");
  const ref = user.collection("impulseItems").doc("coach_pause");
  const created = pastTimestamp(2000);
  const now = Date.now() - 1000;
  await assertSucceeds(card.set({
    userId:ALICE_UID, isUser:false, text:"Review a pause.", actionType:"IMPULSE_PAUSE",
    actionTitle:"Keyboard", actionAmountCents:12999, actionCategory:"General",
    actionExecuted:false, sentAtMillis:now, createdAt:created, updatedAt:created
  }));
  const payload = {
    userId:ALICE_UID, itemName:"Keyboard", estimatedPriceCents:12999, categoryName:"General",
    reasonOne:"Paused from Calm Coach", reasonTwo:"Time to consider the purchase",
    reasonThree:"Review after the timer", coolingHours:24, startedAtMillis:now,
    unlockAtMillis:now+86400000, status:"COOLING", createdAt:created, updatedAt:created
  };
  const confirm = () => alice.runTransaction(async tx => {
    if ((await tx.get(card)).data().actionExecuted) return false;
    tx.set(ref, payload);
    tx.update(card, {actionExecuted:true, updatedAt:pastTimestamp(500)});
    return true;
  });
  const result = await Promise.allSettled([confirm(), confirm()]);
  assert.equal(result.filter(r => r.status === "fulfilled" && r.value === true).length, 1);
  assert.equal(result.filter(r =>
    r.status === "rejected" && r.reason?.code !== "permission-denied"
  ).length, 0);
  assert.equal((await ref.get()).data().estimatedPriceCents, 12999);
  assert.equal((await card.get()).data().actionExecuted, true);
  await assertSucceeds(ref.delete());
  assert.equal((await card.get()).data().actionExecuted, true);
});

test("Credit card issuer credits remain signed and owner-only", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const bobDb = testEnv.authenticatedContext(BOB_UID).firestore();
  const created = pastTimestamp(5000);
  const account = aliceDb.collection("users").doc(ALICE_UID).collection("cashAccounts").doc("card_credit");
  const payload = {
    userId: ALICE_UID,
    name: "Visa",
    accountType: "CREDIT_CARD",
    balanceCents: -3000,
    creditLimitCents: 300000,
    defaultAccount: false,
    lastReconciledAtMillis: 1,
    createdAt: created,
    updatedAt: created,
  };
  await assertSucceeds(account.set(payload));
  await assertSucceeds(account.update({ balanceCents: 2000, updatedAt: pastTimestamp(900) }));
  await assertSucceeds(account.update({ balanceCents: -525, updatedAt: pastTimestamp(800) }));
  await assertFails(account.update({ balanceCents: -1000000001, updatedAt: pastTimestamp(700) }));
  await assertFails(bobDb.collection("users").doc(ALICE_UID).collection("cashAccounts").doc("card_credit").get());
});

test("Linked account transactions: schema accepts atomic balance linkage and keeps account identity immutable", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const created = pastTimestamp(5000);
  const user = aliceDb.collection("users").doc(ALICE_UID);
  const account = user.collection("cashAccounts").doc("acct_chequing");
  const txDoc = user.collection("transactions").doc("tx_linked");

  await assertSucceeds(account.set({
    userId: ALICE_UID,
    name: "Main Chequing",
    accountType: "CHEQUING",
    balanceCents: 10000,
    creditLimitCents: 0,
    defaultAccount: true,
    lastReconciledAtMillis: 0,
    createdAt: created,
    updatedAt: created,
  }));

  await assertSucceeds(aliceDb.runTransaction(async (tx) => {
    tx.set(txDoc, {
      userId: ALICE_UID,
      title: "Groceries",
      amountCents: 1250,
      categoryId: "b_food",
      categoryName: "Groceries & Food",
      moodTag: "ESSENTIAL",
      entryType: "EXPENSE",
      occurredAtMillis: Date.now() - 1000,
      accountId: "acct_chequing",
      accountBalanceDeltaCents: -1250,
      createdAt: created,
      updatedAt: created,
    });
    tx.update(account, { balanceCents: 8750, updatedAt: pastTimestamp(900) });
  }));

  await assertSucceeds(txDoc.update({
    amountCents: 1500,
    accountBalanceDeltaCents: -1500,
    updatedAt: pastTimestamp(800),
  }));
  await assertFails(txDoc.update({
    accountId: "acct_other",
    updatedAt: pastTimestamp(700),
  }));

  await assertSucceeds(user.collection("recurringRules").doc("rule_rent").set({
    userId: ALICE_UID,
    title: "Rent",
    amountCents: 120000,
    entryType: "EXPENSE",
    categoryId: "b_home",
    categoryName: "Home",
    accountId: "acct_chequing",
    cadence: "MONTHLY",
    nextDueAtMillis: Date.now() + 86400000,
    anchorDayOfMonth: 31,
    autoLogEnabled: true,
    active: true,
    lastLoggedPeriodKey: "",
    createdAt: created,
    updatedAt: created,
  }));

  await assertFails(user.collection("recurringRules").doc("rule_bad_anchor").set({
    userId: ALICE_UID,
    title: "Bad anchor",
    amountCents: 2000,
    entryType: "EXPENSE",
    categoryId: "b_home",
    categoryName: "Home",
    accountId: "acct_chequing",
    cadence: "MONTHLY",
    nextDueAtMillis: Date.now() + 86400000,
    anchorDayOfMonth: 32,
    autoLogEnabled: true,
    active: true,
    lastLoggedPeriodKey: "",
    createdAt: created,
    updatedAt: created,
  }));

  await assertSucceeds(user.collection("transactions").doc("tx_transfer").set({
    userId: ALICE_UID,
    title: "Card payment",
    amountCents: 7500,
    categoryId: "transfer",
    categoryName: "Transfer",
    moodTag: "ESSENTIAL",
    entryType: "TRANSFER",
    occurredAtMillis: Date.now() - 1000,
    accountId: "acct_chequing",
    accountBalanceDeltaCents: -7500,
    createdAt: created,
    updatedAt: created,
  }));

  await assertFails(user.collection("recurringRules").doc("rule_transfer").set({
    userId: ALICE_UID,
    title: "Invalid transfer rule",
    amountCents: 5000,
    entryType: "TRANSFER",
    categoryId: "transfer",
    categoryName: "Transfer",
    accountId: "acct_chequing",
    cadence: "MONTHLY",
    nextDueAtMillis: Date.now() + 86400000,
    anchorDayOfMonth: 15,
    autoLogEnabled: true,
    active: true,
    lastLoggedPeriodKey: "",
    createdAt: created,
    updatedAt: created,
  }));
});

test("Debt statement dates and explicit balance reduction must be internally consistent", async () => {
  const db = testEnv.authenticatedContext(ALICE_UID).firestore();
  const user = db.collection("users").doc(ALICE_UID);
  const created = pastTimestamp(5000);
  const debt = {
    userId: ALICE_UID, name: "Card", originalBalanceCents: 100000, currentBalanceCents: 60000,
    aprBasisPoints: 2000, minimumPaymentCents: 5000, dueDayOfMonth: 21, paidOff: false,
    createdAt: created, updatedAt: created,
    statementClosedEpochDay: 20700, statementDueEpochDay: 20725,
  };
  await assertSucceeds(user.collection("debts").doc("d1").set(debt));
  await assertFails(user.collection("debts").doc("bad").set({...debt, statementDueEpochDay: 20699}));
  await assertFails(user.collection("debts").doc("bad2").set({...debt, statementDueEpochDay: 20800}));
  const payment = {
    userId: ALICE_UID, title: "Debt payment", amountCents: 5000, categoryId: "transfer", categoryName: "Transfer",
    moodTag: "PLANNED", entryType: "TRANSFER", occurredAtMillis: Date.now()-1000,
    createdAt: created, updatedAt: created, linkedDebtId: "d1", debtBalanceReductionCents: 3500,
  };
  await assertSucceeds(user.collection("transactions").doc("p1").set(payment));
  await assertFails(user.collection("transactions").doc("p2").set({...payment, debtBalanceReductionCents: 5001}));
  await assertFails(user.collection("transactions").doc("p3").set({...payment, debtBalanceReductionCents: -1}));
  await assertFails(user.collection("transactions").doc("p1").update({debtBalanceReductionCents: 3000}));
});

test("Atomic import receipt is owner-scoped and immutable except one undo transition", async () => {
  const firebase = require("firebase/compat/app");
  require("firebase/compat/firestore");
  const stamp = () => firebase.firestore.FieldValue.serverTimestamp();
  const alice = testEnv.authenticatedContext(ALICE_UID).firestore();
  const bob = testEnv.authenticatedContext(BOB_UID).firestore();
  const ref = alice.collection("users").doc(ALICE_UID).collection("smartDropReceipts").doc("receipt1");
  const row = {fingerprint: "a".repeat(64), createdAt: stamp(), undone: false, changes: [{collection: "transactions", id: "sd_receipt1_tx", created: true, before: null}],
    expenses: 1, bills: 0, savings: 0, debts: 0, buckets: 0, income: false};
  const txRef = alice.collection("users").doc(ALICE_UID).collection("transactions").doc("sd_receipt1_tx");
  const transaction = {userId: ALICE_UID,title: "Lunch",amountCents: 1250,categoryId: "general",categoryName: "General",
    moodTag: "PLANNED",occurredAtMillis: Date.now()-1000,createdAt: stamp(),updatedAt: stamp()};
  const invalidBatch = alice.batch();
  invalidBatch.set(ref,row);
  invalidBatch.set(txRef,{...transaction,amountCents: -1});
  await assertFails(invalidBatch.commit());
  if ((await ref.get()).exists) throw new Error("Receipt committed without valid transaction");
  const batch = alice.batch();
  batch.set(ref,row);
  batch.set(txRef,transaction);
  await assertSucceeds(batch.commit());
  await assertFails(bob.collection("users").doc(ALICE_UID).collection("smartDropReceipts").doc("receipt1").get());
  await assertFails(ref.set(row)); // replay can't overwrite existing receipt
  await assertFails(ref.update({expenses: 2}));
  await assertSucceeds(ref.update({undone: true, undoneAt: stamp()}));
  await assertFails(ref.update({undone: false}));
  await assertFails(ref.delete());
});

test("Shared server timestamp sentinel resolves identically for atomic receipt freshness checks", async () => {
  const firebase = require("firebase/compat/app");
  require("firebase/compat/firestore");
  const stamp = firebase.firestore.FieldValue.serverTimestamp();
  const alice = testEnv.authenticatedContext(ALICE_UID).firestore();
  const user = alice.collection("users").doc(ALICE_UID);
  const receiptRef = user.collection("smartDropReceipts").doc("timestamp_receipt");
  const txRef = user.collection("transactions").doc("sd_timestamp_receipt_tx");
  const batch = alice.batch();
  batch.set(receiptRef, {
    fingerprint: "b".repeat(64), createdAt: stamp, undone: false,
    changes: [{collection: "transactions", id: "sd_timestamp_receipt_tx", created: true, before: null}],
    expenses: 1, bills: 0, savings: 0, debts: 0, buckets: 0, income: false,
  });
  batch.set(txRef, {
    userId: ALICE_UID, title: "Lunch", amountCents: 1250, categoryId: "general", categoryName: "General",
    moodTag: "PLANNED", entryType: "EXPENSE", occurredAtMillis: Date.now() - 1000,
    createdAt: stamp, updatedAt: stamp,
  });
  await assertSucceeds(batch.commit());
  const receiptStamp = (await receiptRef.get()).get("createdAt");
  const transactionStamp = (await txRef.get()).get("updatedAt");
  if (!receiptStamp.isEqual(transactionStamp)) {
    throw new Error(`server timestamps differ: receipt=${receiptStamp.toMillis()} transaction=${transactionStamp.toMillis()}`);
  }
});

test("Operation journals are immutable owner-scoped batch receipts with validated shape", async () => {
  const firebase = require("firebase/compat/app");
  require("firebase/compat/firestore");
  const stamp = () => firebase.firestore.FieldValue.serverTimestamp();
  const alice = testEnv.authenticatedContext(ALICE_UID).firestore();
  const bob = testEnv.authenticatedContext(BOB_UID).firestore();
  const user = alice.collection("users").doc(ALICE_UID);
  const journal = user.collection("operationJournals").doc("batchop_valid");
  const validJournal = {
    userId: ALICE_UID,
    kind: "transaction_batch",
    itemCount: 1,
    payloadHash: "c".repeat(64),
    createdAt: stamp(),
  };

  await assertFails(bob.collection("users").doc(ALICE_UID).collection("operationJournals").doc("batchop_valid").set(validJournal));
  await assertFails(journal.set({...validJournal, itemCount: 0}));
  await assertFails(journal.set({...validJournal, itemCount: 101}));
  await assertFails(journal.set({...validJournal, payloadHash: "not-a-sha256"}));
  await assertFails(journal.set({...validJournal, kind: "other"}));
  await assertFails(journal.set({...validJournal, extra: true}));

  await assertSucceeds(user.set(validProfilePayload(ALICE_UID)));
  const transactionRef = user.collection("transactions").doc("batch_valid_tx");
  const batch = alice.batch();
  batch.set(journal, validJournal);
  batch.update(user, {
    sparkTokens: 40,
    totalTokensEarned: 40,
    updatedAt: stamp(),
  });
  batch.set(transactionRef, {
    userId: ALICE_UID,
    title: "Lunch",
    amountCents: 1250,
    categoryId: "general",
    categoryName: "General",
    moodTag: "PLANNED",
    entryType: "EXPENSE",
    occurredAtMillis: Date.now() - 1000,
    createdAt: stamp(),
    updatedAt: stamp(),
  });
  await assertSucceeds(batch.commit());
  await assertSucceeds(journal.get());
  await assertFails(bob.collection("users").doc(ALICE_UID).collection("operationJournals").doc("batchop_valid").get());
  await assertFails(journal.set(validJournal));
  await assertFails(journal.update({itemCount: 2}));
  await assertFails(journal.delete());
});
