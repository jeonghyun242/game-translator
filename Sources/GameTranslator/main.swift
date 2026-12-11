import Foundation

// 사진 한 장으로 인식·번역 흐름만 시험 (화면 기록 권한 없이):
//   GameTranslator --image 사진.png [--crop x,y,w,h] [--model 모델이름]
// 그 밖에는 앱 창을 띄운다.
if CommandLine.arguments.contains("--image") {
    Task {
        await CLI.run(CommandLine.arguments)
        exit(0)
    }
    dispatchMain()
} else {
    GameTranslatorApp.main()
}
