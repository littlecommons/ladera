#!/usr/bin/env python3
"""Writes Project.xcodeproj with nothing but Python's own library. Files in App/, Widgets/ and Both/ are found by Xcode itself,
so this only needs to run again when a build setting changes. Names and ids are in Brand.xcconfig."""
from pathlib import Path
import hashlib

ROOT = Path(__file__).resolve().parent
objects = {}


def obj(label, isa, **fields):
    key = hashlib.sha256(label.encode()).hexdigest()[:24].upper()
    objects[key] = {"isa": isa, **fields}
    return key


def encode(value, level=0):
    pad = "\t" * level
    if isinstance(value, dict):
        return "{\n" + "".join("\t" * (level + 1) + encode(k) + " = " + encode(v, level + 1) + ";\n" for k, v in value.items()) + pad + "}"
    if isinstance(value, list):
        return "(\n" + "".join("\t" * (level + 1) + encode(v, level + 1) + ",\n" for v in value) + pad + ")"
    return '"' + str(value).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


MODULES = ["Model", "Devices", "Brewing", "Storage", "Exchange", "Simulation", "Assistant"]
brand = obj("brand", "PBXFileReference", lastKnownFileType="text.xcconfig", path="Brand.xcconfig", sourceTree="<group>")
plist = obj("plist", "PBXFileReference", lastKnownFileType="text.plist.xml", path="Info.plist", sourceTree="<group>")
folder = obj("App", "PBXFileSystemSynchronizedRootGroup", path="App", sourceTree="<group>")
widgets = obj("Widgets", "PBXFileSystemSynchronizedRootGroup", path="Widgets", sourceTree="<group>")
both = obj("Both", "PBXFileSystemSynchronizedRootGroup", path="Both", sourceTree="<group>")
package = obj("package", "XCLocalSwiftPackageReference", relativePath="Kit")
product = obj("Kit product", "XCSwiftPackageProductDependency", package=package, productName="Kit")
linked = obj("Kit linked", "PBXBuildFile", productRef=product)
phases = [obj("Sources", "PBXSourcesBuildPhase", buildActionMask="2147483647", files=[], runOnlyForDeploymentPostprocessing="0"),
          obj("Frameworks", "PBXFrameworksBuildPhase", buildActionMask="2147483647", files=[linked], runOnlyForDeploymentPostprocessing="0"),
          obj("Resources", "PBXResourcesBuildPhase", buildActionMask="2147483647", files=[], runOnlyForDeploymentPostprocessing="0")]
glance = obj("Glance product", "XCSwiftPackageProductDependency", package=package, productName="Glance")
appex = obj("appex", "PBXFileReference", explicitFileType="wrapper.app-extension", includeInIndex="0", path="Widgets.appex", sourceTree="BUILT_PRODUCTS_DIR")
widget_phases = [obj("Widget sources", "PBXSourcesBuildPhase", buildActionMask="2147483647", files=[], runOnlyForDeploymentPostprocessing="0"),
                 obj("Widget frameworks", "PBXFrameworksBuildPhase", buildActionMask="2147483647", files=[obj("Glance linked", "PBXBuildFile", productRef=glance)], runOnlyForDeploymentPostprocessing="0"),
                 obj("Widget resources", "PBXResourcesBuildPhase", buildActionMask="2147483647", files=[], runOnlyForDeploymentPostprocessing="0")]
phases.append(obj("Embed", "PBXCopyFilesBuildPhase", buildActionMask="2147483647", dstPath="", dstSubfolderSpec="13", name="Embed widgets", runOnlyForDeploymentPostprocessing="0",
                  files=[obj("Widgets embedded", "PBXBuildFile", fileRef=appex, settings={"ATTRIBUTES": ["RemoveHeadersOnCopy"]})]))
app = obj("app", "PBXFileReference", explicitFileType="wrapper.application", includeInIndex="0", path="App.app", sourceTree="BUILT_PRODUCTS_DIR")
products = obj("Products", "PBXGroup", children=[app, appex], name="Products", sourceTree="<group>")
main = obj("Main", "PBXGroup", children=[brand, plist, folder, widgets, both, products], sourceTree="<group>")

shared, own, small = [], [], []
for name in ("Debug", "Release"):
    debug = name == "Debug"
    shared.append(obj("Project " + name, "XCBuildConfiguration", name=name, baseConfigurationReference=brand, buildSettings={
        "SDKROOT": "iphoneos", "CLANG_ENABLE_MODULES": "YES", "SWIFT_VERSION": "6.0", "SWIFT_STRICT_CONCURRENCY": "complete",
        "SWIFT_APPROACHABLE_CONCURRENCY": "YES", "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor", "ENABLE_USER_SCRIPT_SANDBOXING": "YES", "DEAD_CODE_STRIPPING": "YES",
        "SWIFT_OPTIMIZATION_LEVEL": "-Onone" if debug else "-O", "SWIFT_COMPILATION_MODE": "singlefile" if debug else "wholemodule",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) DEBUG" if debug else "$(inherited)", "ENABLE_TESTABILITY": "YES" if debug else "NO",
        "DEBUG_INFORMATION_FORMAT": "dwarf" if debug else "dwarf-with-dsym", "ONLY_ACTIVE_ARCH": "YES" if debug else "NO"}))
    own.append(obj("App " + name, "XCBuildConfiguration", name=name, buildSettings={
        "PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_MODULE_NAME": "App", "PRODUCT_BUNDLE_IDENTIFIER": "$(BRAND_BUNDLE_ID)", "CODE_SIGN_STYLE": "Automatic", "DEVELOPMENT_TEAM": "U2WQ5695SA",
        "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator", "IPHONEOS_DEPLOYMENT_TARGET": "26.0", "TARGETED_DEVICE_FAMILY": "1,2",
        "CODE_SIGN_ENTITLEMENTS": "Group.entitlements", "GENERATE_INFOPLIST_FILE": "YES", "INFOPLIST_FILE": "Info.plist", "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.food-and-drink",
        "INFOPLIST_KEY_ITSAppUsesNonExemptEncryption": "NO", "INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents": "YES",
        "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone": "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight",
        "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad": "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight",
        "ASSETCATALOG_COMPILER_APPICON_NAME": "$(BRAND_ICON)", "ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS": "YES",
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"]}))
    # The lock screen and the widgets: a program of their own that the system starts. Its id has to begin with the app's.
    small.append(obj("Widgets " + name, "XCBuildConfiguration", name=name, buildSettings={
        "PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_BUNDLE_IDENTIFIER": "$(BRAND_BUNDLE_ID).widgets", "CODE_SIGN_STYLE": "Automatic", "DEVELOPMENT_TEAM": "U2WQ5695SA",
        "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator", "IPHONEOS_DEPLOYMENT_TARGET": "26.0", "TARGETED_DEVICE_FAMILY": "1,2", "SKIP_INSTALL": "YES", "APPLICATION_EXTENSION_API_ONLY": "YES",
        "CODE_SIGN_ENTITLEMENTS": "Group.entitlements", "GENERATE_INFOPLIST_FILE": "YES", "INFOPLIST_FILE": "Widgets-Info.plist",
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"]}))


def configs(label, items):
    return obj(label, "XCConfigurationList", buildConfigurations=items, defaultConfigurationIsVisible="0", defaultConfigurationName="Release")


project_key = hashlib.sha256(b"project").hexdigest()[:24].upper()
widget_target = obj("widget target", "PBXNativeTarget", buildConfigurationList=configs("widget configs", small), buildPhases=widget_phases, buildRules=[], dependencies=[], fileSystemSynchronizedGroups=[widgets, both],
                    name="Widgets", packageProductDependencies=[glance], productName="Widgets", productReference=appex, productType="com.apple.product-type.app-extension")
needs = obj("needs widgets", "PBXTargetDependency", target=widget_target, targetProxy=obj("widgets proxy", "PBXContainerItemProxy", containerPortal=project_key, proxyType="1", remoteGlobalIDString=widget_target, remoteInfo="Widgets"))
target = obj("target", "PBXNativeTarget", buildConfigurationList=configs("app configs", own), buildPhases=phases, buildRules=[], dependencies=[needs], fileSystemSynchronizedGroups=[folder, both],
             name="App", packageProductDependencies=[product], productName="App", productReference=app, productType="com.apple.product-type.application")
project = obj("project", "PBXProject", attributes={"BuildIndependentTargetsInParallel": "1", "LastSwiftUpdateCheck": "2700", "LastUpgradeCheck": "2700"}, buildConfigurationList=configs("project configs", shared),
              developmentRegion="en", hasScannedForEncodings="0", knownRegions=["en", "es", "Base"], mainGroup=main, minimizedProjectReferenceProxies="1", packageReferences=[package], preferredProjectObjectVersion="77",
              productRefGroup=products, projectDirPath="", projectRoot="", targets=[target, widget_target])
out = ROOT / "Project.xcodeproj"
out.mkdir(exist_ok=True)
(out / "project.pbxproj").write_text("// !$*UTF8*$!\n" + encode({"archiveVersion": "1", "classes": {}, "objectVersion": "77", "objects": objects, "rootObject": project}) + "\n")
print(out)
