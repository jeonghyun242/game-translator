# 게임 번역기 (GameTranslator)

화면에 떠 있는 창(아이패드 미러링, 에뮬레이터 등)에서 **일본어 글을 자동으로 찾아 한국어로 번역해 보여주는** 맥 앱입니다.
게임 파일이나 메모리는 건드리지 않고 화면만 읽습니다.

> 아직 초기 단계(0.3)입니다.

## 동작 흐름

```
창 캡처(0.25초마다)
  → 덮개 밑 원문 자리 그림이 읽었을 때와 달라졌으면 덮개를 바로 걷음 (대사 넘어감)
  → 글자 자리만 빠르게 찾기 (Vision 글자 영역, 0.02초)
  → 글자 자리가 더 안 바뀌면(글자가 다 찍힘) 그때 정확 인식 한 번 (애플 Vision, 창 전체)
  → 줄을 글 덩어리로 묶기: 대사 / 이름표 / 퍼즐 문제문 / 메뉴 문구
     (후리가나·버튼 글씨·그림 속 잡음·일본어가 아닌 글자는 버림)
  → ① 애플 번역: 바로 표시
  → ② 로컬 모델(Ollama): 만들어지는 대로 채워서 ①을 대체 (더 정확, 느림)
  → 원문 자리에 바탕색을 칠하고 그 위에 번역을 덮어 씀 (이름표도 함께)
     글이 사라지거나 대사가 넘어가면 바로 걷어냄
  → 화면에 있는 글 전부는 앱 목록에도 (원문과 함께)
```

| 부분 | 파일 | 쓰는 것 |
|---|---|---|
| 창 캡처 | `Capture.swift` | ScreenCaptureKit |
| 글자 줄 찾기·읽기 | `OCR.swift` | Vision (맥 내장) |
| 화면이 바뀌었는지 빠르게 보기 | `Motion.swift` | Vision 글자 영역 찾기, 작은 회색 그림 비교 |
| 글 덩어리 묶기 | `TextLayout.swift` | 글자 크기·줄 간격·위치 관계 규칙 |
| 번역 엔진 | `Translators.swift` | Translation (맥 내장), Ollama |
| 용어집 | `Glossary.swift` | `~/.game-translator/glossary.json` |
| 흐름 제어 | `Pipeline.swift` | — |
| 설정·기록 | `Storage.swift` | UserDefaults, `~/.game-translator/log.jsonl` |
| 원문 위 덮개 | `OverlayPanel.swift` | 클릭이 통과하는 투명 창(NSPanel), 읽는 창 바로 위에 붙음 |
| 앱 화면·자막 띠 | `ContentView.swift`, `RegionPicker.swift`, `SubtitlePanel.swift` | SwiftUI, NSPanel |

## 필요한 것

- Apple Silicon 맥, macOS 26 이상
- 번역 언어 팩: 시스템 설정 → 일반 → 언어 및 지역 → 번역 언어 → 일본어·한국어
- (선택, 권장) [Ollama](https://ollama.com)와 번역 특화 모델 [Hy-MT2](https://huggingface.co/tencent/Hy-MT2-7B-GGUF) (Tencent, Apache-2.0)
  ```bash
  ollama pull hf.co/tencent/Hy-MT2-7B-GGUF:Q4_K_M   # 약 4.6GB, 정확
  ```
  더 가볍게 쓰려면 1.8B(약 1.1GB, 빠르지만 덜 정확)를 받고 `models/Hy-MT2-1.8B.Modelfile`의 안내대로 등록하세요.

## 빌드와 실행

```bash
scripts/build_app.sh
open build/GameTranslator.app
```

처음 실행하면 **화면 기록 권한**을 물어봅니다. 시스템 설정 → 개인정보 보호 및 보안 → 화면 기록에서 허용한 뒤 앱을 다시 여세요.

화면 없이 사진 한 장으로 글 찾기·번역만 시험할 수도 있습니다.

```bash
build/GameTranslator --image 사진.png                       # 찾은 글과 두 엔진 번역 출력
build/GameTranslator --image 사진.png --render 덮은사진.png   # 앱의 덮개를 사진에 그려서 저장
```

임시 서명으로 빌드하기 때문에, **다시 빌드하면 화면 기록 권한이 풀립니다**(서명이 파일 지문이라 빌드마다 바뀜). 설정 목록에서 GameTranslator를 −로 지우고 다시 허용하세요.

## 아이패드 게임에 쓰기 (무선)

맥 기본 AirPlay 수신은 미러링 화면을 다른 앱이 찍지 못하게 막아서(검게 찍힘) 쓸 수 없습니다.
대신 오픈소스 AirPlay 수신 프로그램 [UxPlay](https://github.com/FDH2/UxPlay)(GPLv3, 별도 프로그램)를 씁니다.

1. UxPlay 빌드 (한 번만):
   ```bash
   brew install libplist gstreamer
   git clone https://github.com/FDH2/UxPlay.git && cd UxPlay
   cmake -S . -B build && cmake --build build
   ```
2. UxPlay 실행 (처음 한 번은 GStreamer가 플러그인을 검사하느라 1분쯤 걸립니다):
   ```bash
   ./build/uxplay -n GameMirror -nh -vsync no -vs "osxvideosink force-aspect-ratio=true"
   ```
3. 아이패드를 **맥과 같은 Wi-Fi**에 연결하고, 제어 센터 → 화면 미러링 → **GameMirror**를 고릅니다.
4. 번역 앱에서 `uxplay` 창을 고르고 시작합니다. 플레이는 아이패드에서 평소처럼 하고, 번역은 맥의 uxplay 창 위에 원문을 덮어서 나옵니다.
   ('번역 보여주기'에서 자막 띠로 바꿀 수도 있습니다.)

'고른 창이 뜨면 자동으로 시작'을 켜 두면, 다음부터는 앱을 열어 두고 아이패드에서 미러링만 켜면 번역이 시작됩니다.

유선(USB-C + QuickTime의 iPad 화면 창)도 같은 방법으로 쓸 수 있습니다.

## 용어집

인물 이름이나 호칭처럼 문맥 없이는 틀리기 쉬운 단어를 고정합니다. 글자 인식이 자주 틀리는 이름(예: 탁점 'バ'를 반탁점 'パ'로 읽는 경우)은 틀린 쪽도 같이 넣어 두면 됩니다. 게임마다 `~/.game-translator/glossary.json`을 만들어 쓰세요. 형식은 `examples/glossary.example.json`을 참고하면 됩니다.

```json
{ "先生": "선생님" }
```

애플 번역에는 원문을 미리 바꿔서 넣고, Hy-MT2에는 모델이 공식 지원하는 용어집 형식으로 전달합니다. 이름표의 화자 이름도 용어집으로 바꿉니다.

## 번역 기록

무엇을 읽어서 어떻게 번역했는지 `~/.game-translator/log.jsonl`에 한 줄씩 남습니다. 오역이 나오면 인식 문제(`ja`가 틀림)인지 번역 문제(`quick`/`refined`가 틀림)인지 여기서 가릴 수 있습니다.

## 저장소에 넣지 않는 것

게임 스크린샷, 대사·번역문 모음, 게임별 용어집, 번역 기록은 게임 회사의 저작물이 담기므로 저장소에 올리지 않습니다.

## 앞으로 할 것

보류해 둔 개선 거리는 [ROADMAP.md](ROADMAP.md)에 있습니다.

## 라이선스

이 저장소의 코드는 [MIT 라이선스](LICENSE)입니다.

함께 쓰는 프로그램과 모델은 각자 따로 설치하며, 이 저장소에 포함되지 않습니다.

| 이름 | 라이선스 | 쓰는 방식 |
|---|---|---|
| [UxPlay](https://github.com/FDH2/UxPlay) | GPLv3 | 별도 프로그램으로 실행 (코드를 합치지 않음) |
| [Hy-MT2](https://huggingface.co/tencent/Hy-MT2-7B) (Tencent) | Apache-2.0 | Ollama로 실행 |
| [Ollama](https://github.com/ollama/ollama) | MIT | 별도 프로그램 |

이 앱은 화면에 보이는 글을 읽어 번역만 할 뿐, 게임 파일이나 메모리를 건드리지 않습니다. 게임의 저작물(스크린샷, 대사, 이름, 로고)은 저장소에 넣지 않습니다.
