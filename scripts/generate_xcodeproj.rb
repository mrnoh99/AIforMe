#!/usr/bin/env ruby
# AIforMe.xcodeproj 재생성 스크립트 (gem install xcodeproj). 파일을 추가/삭제했다면 다시 실행.
require 'xcodeproj'

root = File.expand_path('..', __dir__)
Dir.chdir(root)
# 빌드 번호 = 다음 커밋의 커밋 수. 프로젝트 파일에 기록되어 Xcode의 Build 칸에 보인다.
BUILD_NUMBER = ((`git rev-list --count HEAD 2>/dev/null`.to_i) + 1).to_s
FileUtils.rm_rf('AIforMe.xcodeproj')
proj = Xcodeproj::Project.new('AIforMe.xcodeproj')
proj.root_object.attributes['LastUpgradeCheck'] = '1500'

target = proj.new_target(:application, 'AIforMe', :ios, '16.4')
app_group  = proj.main_group.new_group('App', 'App/AIforMe')
core_group = proj.main_group.new_group('AIRouterCore', 'Sources/AIRouterCore')

# 코어(Foundation 전용)를 앱 타깃에 직접 포함 → 패키지 설정 없이 바로 빌드된다.
Dir.glob('App/AIforMe/*.swift').sort.each { |f| target.add_file_references([app_group.new_file(File.basename(f))]) }
Dir.glob('Sources/AIRouterCore/**/*.swift').sort.each do |f|
  rel = f.sub('Sources/AIRouterCore/', '')
  target.add_file_references([core_group.new_file(rel)])
end
app_group.new_file('Info.plist')
target.add_resources([app_group.new_file('Assets.xcassets')])

target.build_configurations.each do |c|
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.example.AIforMe'
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = 'App/AIforMe/Info.plist'
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['INFOPLIST_KEY_CFBundleDisplayName'] = 'AIforMe'
  s['INFOPLIST_KEY_UILaunchScreen_Generation'] = 'YES'
  s['INFOPLIST_KEY_UIApplicationSceneManifest_Generation'] = 'YES'
  s['INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone'] = 'UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight'
  s['INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad'] = 'UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['ASSETCATALOG_COMPILER_APPICON_NAME'] = 'AppIcon'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '16.4'
  s['SWIFT_VERSION'] = '5.0'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['MARKETING_VERSION'] = '1.0'
  s['CURRENT_PROJECT_VERSION'] = BUILD_NUMBER
  s['ENABLE_PREVIEWS'] = 'YES'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks']
end

proj.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(target)
scheme.set_launch_target(target)
scheme.save_as('AIforMe.xcodeproj', 'AIforMe', true)
puts "generated: #{target.source_build_phase.files.count} source files"
