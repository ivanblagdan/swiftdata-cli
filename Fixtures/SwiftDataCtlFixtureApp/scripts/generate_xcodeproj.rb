#!/usr/bin/env ruby

require 'fileutils'
require 'xcodeproj'

root = File.expand_path('..', __dir__)
project_path = File.join(root, 'SwiftDataCtlFixtureApp.xcodeproj')

FileUtils.rm_rf(project_path)
project = Xcodeproj::Project.new(project_path)

project.root_object.attributes['LastUpgradeCheck'] = '1600'
project.root_object.attributes['TargetAttributes'] ||= {}

main_group = project.main_group
app_group = main_group.new_group('SwiftDataCtlFixtureApp', 'SwiftDataCtlFixtureApp')

app_target = project.new_target(:application, 'SwiftDataCtlFixtureApp', :ios, '17.0')

project.build_configurations.each do |configuration|
    configuration.build_settings['SWIFT_VERSION'] = '6.0'
    configuration.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '17.0'
end

app_target.build_configurations.each do |configuration|
    configuration.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.swiftdatactl.fixture'
    configuration.build_settings['INFOPLIST_FILE'] = 'SwiftDataCtlFixtureApp/Info.plist'
    configuration.build_settings['GENERATE_INFOPLIST_FILE'] = 'NO'
    configuration.build_settings['SWIFT_VERSION'] = '6.0'
    configuration.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '17.0'
    configuration.build_settings['TARGETED_DEVICE_FAMILY'] = '1,2'
    configuration.build_settings['CODE_SIGN_STYLE'] = 'Automatic'
    configuration.build_settings['ENABLE_PREVIEWS'] = 'YES'
end

source_files = %w[
    SwiftDataCtlFixtureAppApp.swift
    ContentView.swift
    Models.swift
    FixtureSeeder.swift
    FixtureStore.swift
    FixtureAppState.swift
]

source_files.each do |filename|
    file_ref = app_group.new_file(filename)
    app_target.source_build_phase.add_file_reference(file_ref)
end

info_plist_ref = app_group.new_file('Info.plist')

local_package_reference = project.new(Xcodeproj::Project::Object::XCLocalSwiftPackageReference)
local_package_reference.relative_path = '../..'
project.root_object.package_references << local_package_reference

package_product_dependency = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
package_product_dependency.product_name = 'SwiftDataCtlHost'
package_product_dependency.package = local_package_reference
app_target.package_product_dependencies << package_product_dependency

framework_build_file = project.new(Xcodeproj::Project::Object::PBXBuildFile)
framework_build_file.product_ref = package_product_dependency
app_target.frameworks_build_phase.files << framework_build_file

project.save

puts "Generated #{project_path}"
