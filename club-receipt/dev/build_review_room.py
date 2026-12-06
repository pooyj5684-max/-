"""검토실(review_room.html)을 조립합니다: 템플릿 + 이미지 추출기·증빙 검사기의 검증된 코드.
규칙을 receipt_checker.html / image_extractor.html에서 고친 뒤 실행: python3 dev/build_review_room.py"""
import os
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
ex = open(os.path.join(ROOT, 'image_extractor.html'), encoding='utf-8').read()
ck = open(os.path.join(ROOT, 'receipt_checker.html'), encoding='utf-8').read()
tpl = open(os.path.join(HERE, 'review_room.template.html'), encoding='utf-8').read()
def cut(s, a, b, inc_b=False):
    i = s.index(a); j = s.index(b, i)
    return s[i:j + (len(b) if inc_b else 0)]
parts = {
 'EXTRACT': cut(ex, '/* ===== 파일 형식 판별 ===== */', '/* ===== 파일 하나 처리 ===== */'),
 'ZIPW': cut(ex, '/* ===== ZIP 쓰기', "$('#saveZip')"),
 'SETTINGS': cut(ck, '// 활동보고 승인은 보통', "S.month = defaultMonth;", True),
 'TYPES': cut(ck, 'const TYPES = {', '/* ---------- 상태 ---------- */'),
 'UTIL': cut(ck, 'const kw = ', '/* ---------- 탭 ---------- */'),
 'REGEX': cut(ck, 'const LEAVE_RE', 'function applyContext()'),
 'CHECK': cut(ck, 'function checkReceipt(text) {', "$('#rcRun').onclick"),
 'READTEXT': cut(ck, 'async function readText(f) {', '/* 규칙대로면 strict'),
}
for k, v in parts.items():
    tag = '/*@@' + k + '@@*/'
    assert tpl.count(tag) == 1, k
    tpl = tpl.replace(tag, v.rstrip())
assert '@@' not in tpl
open(os.path.join(ROOT, 'review_room.html'), 'w', encoding='utf-8').write(tpl)
print('ok', len(tpl))
