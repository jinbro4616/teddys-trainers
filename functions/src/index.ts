import Anthropic from "@anthropic-ai/sdk";
import { initializeApp } from "firebase-admin/app";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { defineSecret } from "firebase-functions/params";
import { HttpsError, onCall } from "firebase-functions/v2/https";

initializeApp();

const db = getFirestore();
const ANTHROPIC_API_KEY = defineSecret("ANTHROPIC_API_KEY");

/** Longer than any real booking sentence; caps the input half of the bill. */
const MAX_INPUT_CHARS = 200;
/** Per member per day. A real member never approaches this; a script does. */
const DAILY_QUOTA = 20;
/** Caps the output half. Worst case per call is therefore knowable up front. */
const MAX_OUTPUT_TOKENS = 600;
/** Korea has no DST, so a fixed offset is exact. Mirrors core/time/kst.dart. */
const KST_OFFSET_MS = 9 * 60 * 60 * 1000;

const WEEKDAY_NAMES = ["월", "화", "수", "목", "금", "토", "일"];

/**
 * The response shape, closed on every axis.
 *
 * `status` is an enum rather than a sentence, so the model has no free-text
 * channel out of this endpoint. Someone who steals the callable gets, at most,
 * a list of gym slots and one of four words — not a language model.
 */
const OUTPUT_SCHEMA = {
  type: "object",
  properties: {
    sessions: {
      type: "array",
      items: {
        type: "object",
        properties: {
          dateKey: { type: "string", description: "yyyyMMdd, 한국 시간 기준" },
          classTimeId: {
            type: "string",
            description: "센터 시간표에 있는 classTimeId 값",
          },
        },
        required: ["dateKey", "classTimeId"],
        additionalProperties: false,
      },
    },
    status: {
      type: "string",
      enum: ["ok", "no_match", "ambiguous", "out_of_scope"],
    },
  },
  required: ["sessions", "status"],
  additionalProperties: false,
};

interface ClassTime {
  id: string;
  hour: number;
  minute: number;
  label?: string | null;
  capacity?: number | null;
  weekdays?: number[] | null;
}

/**
 * Mirrors `kDefaultClassTimes` in the app. A gym document with no `classTimes`
 * means "use the standard timetable", so the Function has to agree or it will
 * propose slots the app then discards.
 */
const DEFAULT_CLASS_TIMES: ClassTime[] = [
  "0600",
  "1000",
  "1100",
  "1700",
  "1800",
  "1900",
  "2000",
  "2100",
].map((id) => ({
  id,
  hour: Number(id.slice(0, 2)),
  minute: 0,
  label: "WOD",
  weekdays: [1, 2, 3, 4, 5, 6, 7],
}));

export const parseBooking = onCall(
  {
    region: "asia-northeast3",
    secrets: [ANTHROPIC_API_KEY],
    // Turn this on once the app ships through Play Console / App Store Connect.
    // It rejects calls that do not come from a genuine build of the app, which
    // is the only defence that stops a scripted client outright.
    // enforceAppCheck: true,
  },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "로그인이 필요합니다.");
    }

    const gymId = asNonEmptyString(request.data?.gymId, "gymId");
    const text = asNonEmptyString(request.data?.text, "text");
    if (text.length > MAX_INPUT_CHARS) {
      throw new HttpsError("invalid-argument", "요청이 너무 깁니다.");
    }

    // Signing up is free, so authentication alone is not a gate. Holding a pass
    // at this gym is — that is the line a drive-by caller cannot cross.
    const membership = await db.doc(`users/${uid}/memberships/${gymId}`).get();
    if (!membership.exists) {
      throw new HttpsError("permission-denied", "등록된 센터가 아닙니다.");
    }

    const gym = await db.doc(`gyms/${gymId}`).get();
    if (!gym.exists) {
      throw new HttpsError("not-found", "센터를 찾을 수 없습니다.");
    }

    const now = new Date(Date.now() + KST_OFFSET_MS);
    // Charged before the model runs: a caller who only ever triggers errors
    // still burns their allowance, otherwise failures are a free retry loop.
    await consumeQuota(uid, dateKeyOf(now));

    const classTimes = readClassTimes(gym.get("classTimes"));
    const anthropic = new Anthropic({ apiKey: ANTHROPIC_API_KEY.value() });

    const response = await anthropic.beta.messages.create({
      model: "claude-opus-5",
      max_tokens: MAX_OUTPUT_TOKENS,
      // A policy decline arrives as a normal 200 with stop_reason "refusal".
      // Letting the API re-run it on the recommended fallback keeps a benign
      // request from dying on a classifier false positive.
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      output_config: {
        // The task is narrow, so deep reasoning buys nothing but tokens.
        effort: "low",
        format: { type: "json_schema", schema: OUTPUT_SCHEMA },
      },
      system: [
        {
          type: "text",
          text: buildSystemPrompt({
            now,
            gymName: String(gym.get("name") ?? "센터"),
            classTimes,
            passSummary: summarisePass(membership.data()),
          }),
          // The timetable is identical for every member of this gym, so the
          // second question onward reads the prefix from cache.
          cache_control: { type: "ephemeral" },
        },
      ],
      messages: [{ role: "user", content: text }],
    });

    if (response.stop_reason === "refusal") {
      throw new HttpsError("failed-precondition", "요청을 처리할 수 없습니다.");
    }

    const block = response.content.find((item) => item.type === "text");
    if (!block || block.type !== "text") {
      throw new HttpsError("internal", "응답을 해석하지 못했습니다.");
    }

    return sanitise(JSON.parse(block.text), classTimes);
  }
);

/**
 * Read-check-write in one transaction, the same shape the booking counter uses.
 * `FieldValue.increment` cannot enforce a ceiling, which is the whole point.
 */
async function consumeQuota(uid: string, dateKey: string): Promise<void> {
  const ref = db.doc(`users/${uid}/aiUsage/${dateKey}`);
  await db.runTransaction(async (tx) => {
    const snapshot = await tx.get(ref);
    const used = snapshot.exists ? Number(snapshot.get("count") ?? 0) : 0;
    if (used >= DAILY_QUOTA) {
      throw new HttpsError(
        "resource-exhausted",
        "오늘 사용 한도를 초과했습니다."
      );
    }
    tx.set(
      ref,
      { count: used + 1, updatedAt: FieldValue.serverTimestamp() },
      { merge: true }
    );
  });
}

/**
 * Drops anything the model invented. The app filters again, but a clean wire
 * response means a bug here cannot become a surprise on the client.
 */
function sanitise(raw: unknown, classTimes: ClassTime[]) {
  const known = new Set(classTimes.map((slot) => slot.id));
  const value = (raw ?? {}) as Record<string, unknown>;

  const status = value.status;
  if (
    status !== "ok" &&
    status !== "no_match" &&
    status !== "ambiguous" &&
    status !== "out_of_scope"
  ) {
    throw new HttpsError("internal", "응답을 해석하지 못했습니다.");
  }
  if (status !== "ok") return { status, sessions: [] };

  const sessions = Array.isArray(value.sessions) ? value.sessions : [];
  const cleaned = sessions
    .map((entry) => entry as Record<string, unknown>)
    .filter(
      (entry) =>
        typeof entry?.dateKey === "string" &&
        /^\d{8}$/.test(entry.dateKey) &&
        typeof entry?.classTimeId === "string" &&
        known.has(entry.classTimeId)
    )
    .map((entry) => ({
      dateKey: entry.dateKey as string,
      classTimeId: entry.classTimeId as string,
    }));

  return {
    status: cleaned.length > 0 ? "ok" : "no_match",
    sessions: cleaned,
  };
}

function buildSystemPrompt(input: {
  now: Date;
  gymName: string;
  classTimes: ClassTime[];
  passSummary: string;
}): string {
  const { now, gymName, classTimes, passSummary } = input;
  const today = `${dateKeyOf(now)} (${WEEKDAY_NAMES[weekdayOf(now) - 1]})`;

  const timetable = classTimes
    .map((slot) => {
      const days = (slot.weekdays ?? [1, 2, 3, 4, 5, 6, 7])
        .map((day) => WEEKDAY_NAMES[day - 1])
        .join("");
      const time = `${pad(slot.hour)}:${pad(slot.minute)}`;
      return `- ${slot.id} — ${time} — ${days}${
        slot.label ? ` — ${slot.label}` : ""
      }`;
    })
    .join("\n");

  return [
    "당신은 크로스핏 센터 예약 앱의 문장 해석기입니다.",
    "회원의 한국어 문장을 읽고 예약하려는 수업 슬롯만 골라냅니다.",
    "예약을 실제로 처리하지는 않으며, 가능 여부도 판단하지 않습니다.",
    "",
    `## 오늘 (한국 시간)\n${today}`,
    "",
    `## 센터\n${gymName} · 회원 수강권: ${passSummary}`,
    "",
    `## 예약 가능한 수업 (classTimeId — 시각 — 운영 요일)\n${timetable}`,
    "",
    "## 규칙",
    "- dateKey 는 yyyyMMdd, 한국 시간 기준입니다.",
    "- classTimeId 는 위 목록에 있는 값만 사용합니다. 없는 시간은 만들지 마세요.",
    "- 오늘부터 14일 이내만 고릅니다.",
    "- '다음 주'는 다음 주 월요일부터 시작하는 주를 뜻합니다.",
    "- 요청한 요일에 운영하지 않는 수업이면 그 건은 빼세요.",
    "- 한 번에 최대 10건까지만 고릅니다.",
    "",
    "## status",
    "- ok: 슬롯을 하나 이상 골랐을 때",
    "- no_match: 예약 요청이지만 해당하는 수업이 없을 때",
    "- ambiguous: 날짜나 시각을 특정할 수 없을 때",
    "- out_of_scope: 수업 예약과 무관한 요청일 때",
    "ok 가 아니면 sessions 는 반드시 빈 배열입니다.",
  ].join("\n");
}

function summarisePass(data: FirebaseFirestore.DocumentData | undefined) {
  if (!data) return "없음";
  if (data.type === "count") {
    const remaining =
      Number(data.totalCount ?? 0) - Number(data.usedCount ?? 0);
    return `횟수권 (남은 ${Math.max(remaining, 0)}회)`;
  }
  return "기간권";
}

function readClassTimes(raw: unknown): ClassTime[] {
  if (!Array.isArray(raw) || raw.length === 0) return DEFAULT_CLASS_TIMES;

  const parsed = raw
    .map((entry) => entry as Record<string, unknown>)
    .filter((entry) => typeof entry?.id === "string")
    .map((entry) => ({
      id: entry.id as string,
      hour: Number(entry.hour ?? 0),
      minute: Number(entry.minute ?? 0),
      label: (entry.label as string | null) ?? null,
      capacity: (entry.capacity as number | null) ?? null,
      weekdays: Array.isArray(entry.weekdays)
        ? (entry.weekdays as number[])
        : null,
    }));

  return parsed.length > 0 ? parsed : DEFAULT_CLASS_TIMES;
}

function asNonEmptyString(value: unknown, field: string): string {
  if (typeof value !== "string" || value.trim().length === 0) {
    throw new HttpsError("invalid-argument", `${field} 가 필요합니다.`);
  }
  return value.trim();
}

/** [kst] already carries the +9 shift, so its UTC fields read as Seoul time. */
function dateKeyOf(kst: Date): string {
  return `${kst.getUTCFullYear()}${pad(kst.getUTCMonth() + 1)}${pad(
    kst.getUTCDate()
  )}`;
}

/** 1 = Monday … 7 = Sunday, matching Dart's `DateTime.weekday`. */
function weekdayOf(kst: Date): number {
  return kst.getUTCDay() === 0 ? 7 : kst.getUTCDay();
}

function pad(value: number): string {
  return value.toString().padStart(2, "0");
}
