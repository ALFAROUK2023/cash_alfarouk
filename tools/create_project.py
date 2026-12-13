"""Reproduce the Xcode project without installing XcodeGen. No user data is read."""
from pathlib import Path
import hashlib, json, plistlib

ROOT = Path(__file__).resolve().parents[1]
def uid(s): return hashlib.sha256(s.encode()).hexdigest()[:24].upper()
objects = {}
def add(name, value):
    key = uid(name); objects[key] = value; return key
def quote(s): return json.dumps(s, ensure_ascii=False)
def render(value):
    if isinstance(value, dict): return '{ ' + ' '.join(f'{quote(k)} = {render(v)};' for k,v in value.items()) + ' }'
    if isinstance(value, list): return '( ' + ', '.join(render(v) for v in value) + ' )'
    return quote(str(value))

info = {
    'CFBundleDevelopmentRegion':'ar', 'CFBundleDisplayName':'alfarouk_cash', 'CFBundleExecutable':'$(EXECUTABLE_NAME)',
    'CFBundleIdentifier':'$(PRODUCT_BUNDLE_IDENTIFIER)', 'CFBundleInfoDictionaryVersion':'6.0', 'CFBundleName':'$(PRODUCT_NAME)',
    'CFBundlePackageType':'APPL', 'CFBundleShortVersionString':'$(MARKETING_VERSION)', 'CFBundleVersion':'$(CURRENT_PROJECT_VERSION)',
    'LSRequiresIPhoneOS':True, 'NSFaceIDUsageDescription':'فتح سجل alfarouk_cash وحماية بياناتك المالية.',
    'UILaunchScreen':{}, 'UISupportedInterfaceOrientations':['UIInterfaceOrientationPortrait','UIInterfaceOrientationLandscapeLeft','UIInterfaceOrientationLandscapeRight'],
    'UIApplicationSupportsIndirectInputEvents':True,
    'LSSupportsOpeningDocumentsInPlace':True,
    'UIAppFonts':['Arabic-Regular.ttf','Arabic-SemiBold.ttf'],
    'CFBundleDocumentTypes':[{'CFBundleTypeName':'نسخة alfarouk_cash وكشف جيب','CFBundleTypeRole':'Viewer','LSHandlerRank':'Alternate','LSItemContentTypes':['public.json','public.pdf','com.microsoft.excel.xls','org.openxmlformats.spreadsheetml.sheet']}],
}
(ROOT/'CashAlfarouk/Info.plist').write_bytes(plistlib.dumps(info,sort_keys=False))
source_refs, build_refs = [], []
for path in sorted((ROOT/'CashAlfarouk').glob('*.swift')):
    ref = add(path.name, {'isa':'PBXFileReference','lastKnownFileType':'sourcecode.swift','path':path.name,'sourceTree':'<group>'})
    source_refs.append(ref); build_refs.append(add('build:'+path.name,{'isa':'PBXBuildFile','fileRef':ref}))
assets = add('assets',{'isa':'PBXFileReference','lastKnownFileType':'folder.assetcatalog','path':'Assets.xcassets','sourceTree':'<group>'})
asset_build = add('asset-build',{'isa':'PBXBuildFile','fileRef':assets})
info_ref = add('info',{'isa':'PBXFileReference','lastKnownFileType':'text.plist.xml','path':'Info.plist','sourceTree':'<group>'})
font_refs, font_builds = [], []
for font in sorted((ROOT/'CashAlfarouk').glob('*.ttf')):
    ref = add(font.name, {'isa':'PBXFileReference','lastKnownFileType':'file','path':font.name,'sourceTree':'<group>'})
    font_refs.append(ref); font_builds.append(add('font-build:'+font.name,{'isa':'PBXBuildFile','fileRef':ref}))
app_group = add('app-group',{'isa':'PBXGroup','children':source_refs+font_refs+[assets,info_ref],'path':'CashAlfarouk','sourceTree':'<group>'})
product = add('product',{'isa':'PBXFileReference','explicitFileType':'wrapper.application','path':'CashAlfarouk.app','sourceTree':'BUILT_PRODUCTS_DIR'})
test_product = add('test-product',{'isa':'PBXFileReference','explicitFileType':'wrapper.cfbundle','path':'CashAlfaroukTests.xctest','sourceTree':'BUILT_PRODUCTS_DIR'})
test_ref = add('test-ref',{'isa':'PBXFileReference','lastKnownFileType':'sourcecode.swift','path':'CoreTests.swift','sourceTree':'<group>'})
test_group = add('test-group',{'isa':'PBXGroup','children':[test_ref],'path':'CashAlfaroukTests','sourceTree':'<group>'})
products = add('products',{'isa':'PBXGroup','children':[product,test_product],'name':'Products','sourceTree':'<group>'})
group = add('root-group',{'isa':'PBXGroup','children':[app_group,test_group,products],'sourceTree':'<group>'})
sources = add('sources',{'isa':'PBXSourcesBuildPhase','buildActionMask':2147483647,'files':build_refs,'runOnlyForDeploymentPostprocessing':0})
resources = add('resources',{'isa':'PBXResourcesBuildPhase','buildActionMask':2147483647,'files':[asset_build]+font_builds,'runOnlyForDeploymentPostprocessing':0})
frameworks = add('frameworks',{'isa':'PBXFrameworksBuildPhase','buildActionMask':2147483647,'files':[],'runOnlyForDeploymentPostprocessing':0})
test_build = add('test-build',{'isa':'PBXBuildFile','fileRef':test_ref})
test_sources = add('test-sources',{'isa':'PBXSourcesBuildPhase','buildActionMask':2147483647,'files':[test_build],'runOnlyForDeploymentPostprocessing':0})
test_frameworks = add('test-frameworks',{'isa':'PBXFrameworksBuildPhase','buildActionMask':2147483647,'files':[],'runOnlyForDeploymentPostprocessing':0})
def configs(prefix, settings):
    ids = []
    for mode in ['Debug','Release']:
        config = dict(settings)
        config.update({'SWIFT_OPTIMIZATION_LEVEL':'-Onone' if mode == 'Debug' else '-O','DEBUG_INFORMATION_FORMAT':'dwarf' if mode == 'Debug' else 'dwarf-with-dsym'})
        if mode == 'Debug': config['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = 'DEBUG'
        ids.append(add(prefix+mode,{'isa':'XCBuildConfiguration','buildSettings':config,'name':mode}))
    return add(prefix+'configs',{'isa':'XCConfigurationList','buildConfigurations':ids,'defaultConfigurationIsVisible':0,'defaultConfigurationName':'Release'})
common = {'SDKROOT':'iphoneos','IPHONEOS_DEPLOYMENT_TARGET':'17.0','SWIFT_VERSION':'5.0','CLANG_ENABLE_MODULES':'YES','CLANG_ENABLE_OBJC_ARC':'YES','ENABLE_TESTABILITY':'YES'}
project_configs = configs('project-',common)
app_configs = configs('app-',{'PRODUCT_BUNDLE_IDENTIFIER':'com.alfarouk.cash.ios','PRODUCT_NAME':'$(TARGET_NAME)','INFOPLIST_FILE':'CashAlfarouk/Info.plist','TARGETED_DEVICE_FAMILY':'1,2','MARKETING_VERSION':'0.2.0','CURRENT_PROJECT_VERSION':'2','CODE_SIGN_STYLE':'Automatic','ASSETCATALOG_COMPILER_APPICON_NAME':'AppIcon','OTHER_LDFLAGS':'$(inherited) -lz','SWIFT_EMIT_LOC_STRINGS':'YES','ENABLE_USER_SCRIPT_SANDBOXING':'YES'})
test_configs = configs('test-',{'PRODUCT_BUNDLE_IDENTIFIER':'com.alfarouk.cash.ios.tests','PRODUCT_NAME':'$(TARGET_NAME)','GENERATE_INFOPLIST_FILE':'YES','TEST_HOST':'$(BUILT_PRODUCTS_DIR)/CashAlfarouk.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/CashAlfarouk','BUNDLE_LOADER':'$(TEST_HOST)','CODE_SIGN_STYLE':'Automatic','TARGETED_DEVICE_FAMILY':'1,2'})
target = add('target',{'isa':'PBXNativeTarget','buildConfigurationList':app_configs,'buildPhases':[sources,frameworks,resources],'buildRules':[],'dependencies':[],'name':'CashAlfarouk','productName':'CashAlfarouk','productReference':product,'productType':'com.apple.product-type.application'})
proxy = add('proxy',{'isa':'PBXContainerItemProxy','containerPortal':uid('project'),'proxyType':1,'remoteGlobalIDString':target,'remoteInfo':'CashAlfarouk'})
dependency = add('dependency',{'isa':'PBXTargetDependency','target':target,'targetProxy':proxy})
test_target = add('test-target',{'isa':'PBXNativeTarget','buildConfigurationList':test_configs,'buildPhases':[test_sources,test_frameworks],'buildRules':[],'dependencies':[dependency],'name':'CashAlfaroukTests','productName':'CashAlfaroukTests','productReference':test_product,'productType':'com.apple.product-type.bundle.unit-test'})
project = add('project',{'isa':'PBXProject','attributes':{'BuildIndependentTargetsInParallel':'YES','LastUpgradeCheck':'1600'},'buildConfigurationList':project_configs,'compatibilityVersion':'Xcode 14.0','developmentRegion':'ar','hasScannedForEncodings':0,'knownRegions':['ar','en','Base'],'mainGroup':group,'productRefGroup':products,'projectDirPath':'','projectRoot':'','targets':[target,test_target]})
directory = ROOT/'CashAlfarouk.xcodeproj'; directory.mkdir(exist_ok=True)
text = '// !$*UTF8*$!\n' + render({'archiveVersion':1,'classes':{},'objectVersion':56,'objects':objects,'rootObject':project}) + '\n'
(directory/'project.pbxproj').write_text(text,encoding='utf-8')
schemes = directory/'xcshareddata/xcschemes'; schemes.mkdir(parents=True,exist_ok=True)
def reference(ident, name): return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ident}" BuildableName="{name}" BlueprintName="{name.split(".")[0]}" ReferencedContainer="container:CashAlfarouk.xcodeproj"/>'
(schemes/'CashAlfarouk.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3"><BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{reference(target,'CashAlfarouk.app')}</BuildActionEntry></BuildActionEntries></BuildAction><TestAction buildConfiguration="Debug" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO">{reference(test_target,'CashAlfaroukTests.xctest')}</TestableReference></Testables></TestAction><LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{reference(target,'CashAlfarouk.app')}</BuildableProductRunnable></LaunchAction><ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{reference(target,'CashAlfarouk.app')}</BuildableProductRunnable></ProfileAction><AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/></Scheme>''',encoding='utf-8')
catalog = ROOT/'CashAlfarouk/Assets.xcassets'; icon = catalog/'AppIcon.appiconset'; icon.mkdir(parents=True,exist_ok=True)
(catalog/'Contents.json').write_text(json.dumps({'info':{'author':'xcode','version':1}}))
(icon/'Contents.json').write_text(json.dumps({'images':[{'filename':'AppIcon.png','idiom':'universal','platform':'ios','size':'1024x1024'}],'info':{'author':'xcode','version':1}}))
try:
    from PIL import Image, ImageDraw
    image = Image.new('RGB',(1024,1024),'#0E1C18'); draw = ImageDraw.Draw(image)
    points = [(29,79),(29,29),(79,29),(79,43),(45,43),(45,51),(70,51),(70,65),(45,65),(45,79)]
    draw.polygon([(round(x*1024/108),round(y*1024/108)) for x,y in points],fill='#D9BD7E'); image.save(icon/'AppIcon.png')
except ImportError:
    if not (icon/'AppIcon.png').exists(): raise
print(f'Generated Xcode project: {len(source_refs)} Swift files, app + XCTest targets')
