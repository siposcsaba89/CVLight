cmake_minimum_required(VERSION 3.20)

set_property(GLOBAL PROPERTY USE_FOLDERS ON)

project(CVLight)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED TRUE)

option(BUILD_EXAMPLES "Build cv examples" ON)

if (NOT TARGET ::color)
    find_package(color REQUIRED)
endif()

if (NOT TARGET ::napalm)
    find_package(napalm REQUIRED)
endif()

find_package(Eigen3 REQUIRED CONFIG)

set(PUBLIC_HDRS
    include/CVLight/cv_light.h
    include/CVLight/convert.h
    include/CVLight/detail.h
    include/CVLight/highlights.h
    include/CVLight/light_base.h
    include/CVLight/retouch.h
    include/CVLight/rgb_linearize.h
    include/CVLight/hue_sat_map_correction.h
    include/CVLight/tone_mapping.h
    include/CVLight/histogram.h
)

set(SRCS 
    src/cv_light.cpp
    src/convert.cpp
    src/detail.cpp
    src/highlights.cpp
    src/light_base.cpp
    src/retouch.cpp
    src/rgb_linearize.cpp
    src/hue_sat_map_correction.cpp
    src/tone_mapping.cpp
    src/histogram.cpp
)
 
add_library(${PROJECT_NAME} ${PUBLIC_HDRS} ${SRCS})
set (PROGRAMS 
    src/kernels/spirv/convolv.spv
    src/kernels/spirv/kernel_convert.spv
    src/kernels/spirv/demosaic_dfpd.spv
    src/kernels/spirv/detail.spv
    src/kernels/spirv/detail_dct.spv
    src/kernels/spirv/highlights.spv
    src/kernels/spirv/light_base.spv
    src/kernels/spirv/retouch.spv
    src/kernels/spirv/linearize.spv
    src/kernels/spirv/kernel_histogram.spv
    src/kernels/spirv/hsv_map_correct.spv
    src/kernels/spirv/tone_mapping.spv
)
# Kernels are embedded into the library by default, so installed/copied binaries work anywhere.
# Turn CVLIGHT_EMBED_PROGRAM_FILES off (development only) to load the kernels from the source tree at
# runtime, which allows editing kernels without rebuilding.
option(CVLIGHT_EMBED_PROGRAM_FILES "Embed kernels into the library (OFF: load from the source tree at runtime, dev only)" ON)
set(COMPILE_IN_BUILD_TYPE_IF_POSSIBLE FALSE)
if (CVLIGHT_EMBED_PROGRAM_FILES)
    set(PROGRAM_RUNTIME_SOURCE_DIR ".")
else()
    set(PROGRAM_RUNTIME_SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/src/kernels/spirv")
endif()
message(STATUS "CVLight kernels: embed=${CVLIGHT_EMBED_PROGRAM_FILES}, runtime dir=${PROGRAM_RUNTIME_SOURCE_DIR}")

create_programs("${PROGRAMS}"
    output ${PROJECT_NAME}
    ${COMPILE_IN_BUILD_TYPE_IF_POSSIBLE}
    ${CVLIGHT_EMBED_PROGRAM_FILES}
    ${PROGRAM_RUNTIME_SOURCE_DIR}
)

add_library(::${PROJECT_NAME} ALIAS ${PROJECT_NAME})
# The public classes carry no export macros, so do not hide symbols; on Windows export everything
# from the DLL for shared builds.
if (BUILD_SHARED_LIBS AND WIN32)
    set_target_properties(${PROJECT_NAME} PROPERTIES WINDOWS_EXPORT_ALL_SYMBOLS ON)
endif()

set_target_properties(${PROJECT_NAME} PROPERTIES DEBUG_POSTFIX _d)
set_target_properties(${PROJECT_NAME} PROPERTIES RELWITHDEBINFO_POSTFIX _rd)
set_target_properties(${PROJECT_NAME} PROPERTIES FOLDER libs)

if (MSVC)
    target_compile_options(${PROJECT_NAME} PRIVATE "/MP")
endif()

source_group("CVLight" FILES ${PUBLIC_HDRS})
source_group("src\\cvlight" FILES ${SRCS})


target_link_libraries(${PROJECT_NAME} 
    PUBLIC 
        ::color ::napalm Eigen3::Eigen
        )

include(GenerateExportHeader)
generate_export_header(${PROJECT_NAME} EXPORT_FILE_NAME ${CMAKE_BINARY_DIR}/gen/${PROJECT_NAME}/${PROJECT_NAME}_export.h)


target_include_directories(${PROJECT_NAME} 
    PUBLIC 
        $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
        $<BUILD_INTERFACE:${CMAKE_BINARY_DIR}/gen>
        $<INSTALL_INTERFACE:include/${PROJECT_NAME}>
)

include(CMakePackageConfigHelpers)
write_basic_package_version_file(
  "${CMAKE_CURRENT_BINARY_DIR}/gen/${PROJECT_NAME}-config-version.cmake"
  VERSION 0.0.1
  COMPATIBILITY AnyNewerVersion
)

configure_file(cmake/${PROJECT_NAME}-config.cmake.in ${PROJECT_NAME}-config.cmake @ONLY)
install(TARGETS ${PROJECT_NAME} EXPORT ${PROJECT_NAME}-targets DESTINATION 
    ARCHIVE DESTINATION lib LIBRARY DESTINATION lib RUNTIME DESTINATION bin)
install(FILES 
        ${CMAKE_CURRENT_BINARY_DIR}/${PROJECT_NAME}-config.cmake 
        ${CMAKE_CURRENT_BINARY_DIR}/gen/${PROJECT_NAME}-config-version.cmake
    DESTINATION 
        lib/cmake/${PROJECT_NAME})
    
install(EXPORT ${PROJECT_NAME}-targets NAMESPACE :: DESTINATION lib/cmake/${PROJECT_NAME})

#installing cvlight hdrs
install(FILES
    ${CMAKE_BINARY_DIR}/gen/${PROJECT_NAME}/${PROJECT_NAME}_export.h
	${PUBLIC_HDRS}
    DESTINATION include/${PROJECT_NAME}/${PROJECT_NAME})

if (BUILD_EXAMPLES)
    add_subdirectory(samples/tests)
endif()
    
if (BUILD_TESTING)
    find_package(Boost CONFIG REQUIRED COMPONENTS filesystem unit_test_framework)
    if (NOT TARGET ::plutils)
        find_package(plutils REQUIRED)
    endif()
    add_executable(test_file_utils tests/test_file_utils.cpp)
    set_target_properties(test_file_utils PROPERTIES DEBUG_POSTFIX _d)
    set_target_properties(test_file_utils PROPERTIES RELWITHDEBINFO_POSTFIX _rd)
    set_target_properties(test_file_utils PROPERTIES FOLDER tests)
    if (MSVC)
        target_compile_options(test_file_utils PRIVATE "/MP")
    endif()
    install(TARGETS test_file_utils DESTINATION bin/tests/CVLight)
    target_link_libraries(test_file_utils PRIVATE ::${PROJECT_NAME} ::plutils Boost::filesystem Boost::unit_test_framework)
    #include(CTest)
    enable_testing()
    add_test(NAME test_file_utils COMMAND test_file_utils)
endif()
option(BUILD_UNIT_TESTS "Build the unit tests" OFF)
if (BUILD_UNIT_TESTS)
    enable_testing()
    add_test(NAME CVLight_kernels_are_compiled COMMAND ${CMAKE_COMMAND}
        -DKERNELS=${CMAKE_CURRENT_SOURCE_DIR}/src/kernels -P ${CMAKE_CURRENT_SOURCE_DIR}/cmake/check_kernels.cmake)
endif()

# uninstall target
if(NOT TARGET uninstall)
    configure_file(
        "${CMAKE_CURRENT_SOURCE_DIR}/cmake/cmake_uninstall.cmake.in"
        "${CMAKE_CURRENT_BINARY_DIR}/cmake_uninstall.cmake"
        IMMEDIATE @ONLY)

    add_custom_target(uninstall
        COMMAND ${CMAKE_COMMAND} -P ${CMAKE_CURRENT_BINARY_DIR}/cmake_uninstall.cmake)
    set_target_properties(uninstall PROPERTIES FOLDER CMakePredefinedTargets)
endif()
    
