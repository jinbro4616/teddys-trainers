// Firestore에 더미 센터 2개를 심습니다 (README "Firebase 연결하기" 10번).
//
// 보안 규칙이 `gyms` 쓰기를 전면 금지하므로 앱으로는 넣을 수 없습니다. 서비스
// 계정 키로 규칙을 우회하는 관리자 권한이 필요합니다.
//
//   npm install firebase-admin
//   node tool/seed_gyms.mjs ~/Downloads/<프로젝트>-firebase-adminsdk-*.json
//
// 값은 lib/data/in_memory/in_memory_backend.dart 의 InMemoryBackend.seedGyms()
// 와 일치해야 합니다. 인메모리로 보던 화면이 Firebase 모드에서도 같아야 두
// 백엔드를 비교하며 디버깅할 수 있습니다.
//
// 문서를 통째로 덮어쓰므로 몇 번을 돌려도 결과가 같습니다.

import { readFileSync } from 'node:fs';
import { initializeApp, cert } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

const keyPath = process.argv[2] ?? process.env.GOOGLE_APPLICATION_CREDENTIALS;
if (!keyPath) {
  console.error('사용법: node tool/seed_gyms.mjs <서비스계정키.json>');
  process.exit(1);
}

/** 기본 시간표. lib/features/gym/domain/class_time.dart 의 kDefaultClassTimes. */
const defaultClassTimes = ['0600', '1000', '1100', '1700', '1800', '1900', '2000', '2100'].map(
  (id) => ({
    id,
    hour: Number(id.slice(0, 2)),
    minute: 0,
    durationMinutes: 60,
    capacity: null,
    weekdays: [1, 2, 3, 4, 5, 6, 7],
    label: 'WOD',
  }),
);

const gyms = {
  'box-gangnam': {
    name: '크로스핏 강남 박스',
    address: '서울 강남구 테헤란로 123',
    description: '기본 시간표(8개 슬롯) · 정원 25명',
    imageUrl: null,
    timeZone: 'Asia/Seoul',
    defaultCapacity: 25,
    classTimes: defaultClassTimes,
  },
  'box-seongsu': {
    name: '크로스핏 성수 박스',
    address: '서울 성동구 아차산로 45',
    description: '센터 커스텀 시간표 · 정원 15명 · 일요일 휴무',
    imageUrl: null,
    timeZone: 'Asia/Seoul',
    defaultCapacity: 15,
    // 센터별 커스터마이즈가 실제로 동작하는지 눈으로 확인하기 위한 데이터입니다.
    // 07시는 평일만, 20시는 월·수·금에 정원 8명.
    classTimes: [
      {
        id: '0700',
        hour: 7,
        minute: 0,
        durationMinutes: 60,
        capacity: null,
        weekdays: [1, 2, 3, 4, 5],
        label: '모닝 WOD',
      },
      {
        id: '0900',
        hour: 9,
        minute: 0,
        durationMinutes: 60,
        capacity: null,
        weekdays: [1, 2, 3, 4, 5, 6, 7],
        label: '오픈짐',
      },
      {
        id: '1800',
        hour: 18,
        minute: 0,
        durationMinutes: 60,
        capacity: null,
        weekdays: [1, 2, 3, 4, 5, 6, 7],
        label: 'WOD',
      },
      {
        id: '2000',
        hour: 20,
        minute: 0,
        durationMinutes: 60,
        capacity: 8,
        weekdays: [1, 3, 5],
        label: '체력 강화',
      },
    ],
  },
};

const serviceAccount = JSON.parse(readFileSync(keyPath, 'utf8'));
initializeApp({ credential: cert(serviceAccount) });

const db = getFirestore();
const batch = db.batch();
for (const [id, data] of Object.entries(gyms)) {
  batch.set(db.collection('gyms').doc(id), data);
}
await batch.commit();

console.log(`프로젝트 ${serviceAccount.project_id} 에 센터 ${Object.keys(gyms).length}개를 심었습니다.`);
for (const [id, data] of Object.entries(gyms)) {
  console.log(`  gyms/${id}  ${data.name}  슬롯 ${data.classTimes.length}개  정원 ${data.defaultCapacity}`);
}
process.exit(0);
