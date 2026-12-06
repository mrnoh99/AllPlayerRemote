# AllPlayerRemote 작업 규칙

- **푸시 후 CI 통과하면 `main` 에 올린다**: 작업은 브랜치에서 하고 PR 을 연다(`main` 에는 직접 푸시하지 않는다).
  GitHub Actions 가 모두 성공하면 사용자 확인을 다시 묻지 않고 `main` 에 머지한다
  (`gh api -X PUT repos/mrnoh99/AllPlayerRemote/pulls/<번호>/merge -f merge_method=merge`). 실패하면 원인을 고치고 다시 올린다.
  머지가 권한으로 막히면 우회하지 말고 사용자에게 알린다.
- **빌드 번호 증가**: 앱에 영향을 주는 변경을 커밋할 때마다 `project.yml` 과 `AllPlayerRemote.xcodeproj/project.pbxproj` 의
  `CURRENT_PROJECT_VERSION` 을 1 올리고 같은 커밋에 포함한다. (문서만 바꾸는 커밋은 제외)
- 소스는 `AppleMusicRemote/` 폴더 동기화 그룹이라 파일을 추가·삭제해도 프로젝트 파일은 고치지 않는다.
- 사용자 안내와 커밋 외 문서는 한국어로 쓴다. "CI 통과"와 "기기에서 확인됨"을 구분해서 보고한다.
- 짝 앱 **AllPlayer**(mrnoh99/AllPlayer)와 프로토콜(`FWProtocol.swift`, `Messages.swift`)을 맞춘다.
- 이 앱은 리모컨 전용이다. 아이패드 재생·Apple Music 제어 코드는 AllPlayer 에 둔다.
