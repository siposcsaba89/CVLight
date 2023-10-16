cmake_minimum_required(VERSION 3.0)

set_property(GLOBAL PROPERTY USE_FOLDERS ON)
if (CMAKE_VERSION VERSION_GREATER 3.12.0)
  cmake_policy(SET CMP0074 NEW)
endif()

project(CVLight)

set(CMAKE_CXX_STANDARD 11)
set(CMAKE_CXX_STANDARD_REQUIRED TRUE)

option(BUILD_EXAMPLES "Build cv examples" ON)

if (NOT TARGET ::plutils)
    find_package(plutils REQUIRED)
endif()


if (NOT TARGET ::napalm)
    find_package(napalm REQUIRED)
endif()

find_package(libjpeg-turbo CONFIG REQUIRED)
find_package(Eigen3 REQUIRED CONFIG)
find_package(dng_sdk REQUIRED)
find_package(OpenCV REQUIRED)

set(Boost_USE_STATIC_LIBS        OFF) # only find static libs
set(Boost_USE_MULTITHREADED      ON)
set(Boost_USE_STATIC_RUNTIME    OFF)
find_package(Boost REQUIRED COMPONENTS
             filesystem regex)


set(PUBLIC_HDRS
    include/CVLight/cv_light.h
    include/CVLight/color_temperature.h
    include/CVLight/utils.h
    include/CVLight/raw.h
    include/CVLight/convert.h
    include/CVLight/rgb_linearize.h
    include/CVLight/hue_sat_map_correction.h
    include/CVLight/tone_mapping.h
    include/CVLight/histogram.h
    include/CVLight/img_io.h
)

set(SRCS 
    src/cv_light.cpp
    src/color_temperature.cpp
    src/utils.cpp
    src/raw.cpp
    src/convert.cpp
    src/rgb_linearize.cpp
    src/hue_sat_map_correction.cpp
    src/tone_mapping.cpp
    src/histogram.cpp
)
set(SRCS_IMG_IO
    src/img_io/img_io.cpp
    src/img_io/io_jpeg.cpp
    src/img_io/io_jpeg.h
)

set(PUBLIC_HDRS_RAWLIGHT
    include/raw_light/raw_light.h
)

set(SRCS_RAWLIGHT
    src/raw_light/raw_light.cpp
    #src/raw_light/dcraw.cpp
)
 
add_library(${PROJECT_NAME} ${PUBLIC_HDRS} ${SRCS} ${PUBLIC_HDRS_RAWLIGHT} ${SRCS_RAWLIGHT} ${SRCS_IMG_IO})
set (PROGRAMS 
    src/kernels/convolv.cl
    src/kernels/kernel_convert.cl
    src/kernels/demosaic_dfpd.cl #directional filtering posterior decision
    src/kernels/linearize.cl
    src/kernels/kernel_histogram.cl
    src/kernels/hsv_map_correct.cl
    src/kernels/tone_mapping.cl
)
option(EMBED_PROGRAM_FILES "Embed kernels into the library" FALSE)
set(COMPILE_IN_BUILD_TYPE_IF_POSSIBLE FALSE)
set (PROGRAM_RUNTIME_SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/src/kernels" CACHE STRING "Kernel prefix path" FORCE)
message(STATUS ${PROGRAM_RUNTIME_SOURCE_DIR})

create_programs("${PROGRAMS}"
    output ${PROJECT_NAME}
    COMPILE_IN_BUILD_TYPE_IF_POSSIBLE 
    ${EMBED_PROGRAM_FILES}
    ${PROGRAM_RUNTIME_SOURCE_DIR}
)

add_library(::${PROJECT_NAME} ALIAS ${PROJECT_NAME})
if (BUILD_SHARED_LIBS)
    set_target_properties(${PROJECT_NAME} PROPERTIES CXX_VISIBILITY_PRESET hidden)
    set_target_properties(${PROJECT_NAME} PROPERTIES VISIBILITY_INLINES_HIDDEN 1)
endif()
set_target_properties(${PROJECT_NAME} PROPERTIES DEBUG_POSTFIX _d)
set_target_properties(${PROJECT_NAME} PROPERTIES RELWITHDEBINFO_POSTFIX _rd)
set_target_properties(${PROJECT_NAME} PROPERTIES FOLDER libs)
target_compile_definitions(${PROJECT_NAME} PRIVATE -DNO_JASPER=1 -DNO_JPEG=1 -DNO_LCMS=1)

if (MSVC)
    target_compile_options(${PROJECT_NAME} PRIVATE "/MP")
endif()

source_group("CVLight" FILES ${PUBLIC_HDRS})
source_group("raw_light" FILES ${PUBLIC_HDRS_RAWLIGHT})
source_group("src\\cvlight" FILES ${SRCS})
source_group("src\\cvlight\\img_io" FILES ${SRCS_IMG_IO})
source_group("src\\raw_light" FILES ${SRCS_RAWLIGHT})


target_link_libraries(${PROJECT_NAME} 
    PUBLIC 
        ::napalm Eigen3::Eigen ::plutils
        Boost::filesystem
        Boost::disable_autolinking
        Boost::dynamic_linking
        Boost::regex
        adobe::dng_sdk 
        $<IF:$<TARGET_EXISTS:libjpeg-turbo::turbojpeg>,libjpeg-turbo::turbojpeg,libjpeg-turbo::turbojpeg-static>
        ${OpenCV_LIBRARIES}
        ${JPEG_LIBRARIES}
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
#installing raw_light hdrs
install(FILES
    ${CMAKE_BINARY_DIR}/gen/${PROJECT_NAME}/${PROJECT_NAME}_export.h
	${PUBLIC_HDRS_RAWLIGHT}
    DESTINATION include/${PROJECT_NAME}/raw_light/)

if (BUILD_EXAMPLES)
    add_subdirectory(samples/tests)
endif()
    
if (BUILD_TESTING)
    find_package(Boost REQUIRED COMPONENTS unit_test_framework)
    add_executable(test_file_utils tests/test_file_utils.cpp)
    set_target_properties(test_file_utils PROPERTIES DEBUG_POSTFIX _d)
    set_target_properties(test_file_utils PROPERTIES RELWITHDEBINFO_POSTFIX _rd)
    set_target_properties(test_file_utils PROPERTIES FOLDER tests)
    if (MSVC)
        target_compile_options(test_file_utils PRIVATE "/MP")
    endif()
    install(TARGETS test_file_utils DESTINATION bin/tests/CVLight)
    target_link_libraries(test_file_utils PRIVATE ::${PROJECT_NAME} Boost::unit_test_framework)
    #include(CTest)
    enable_testing()
    add_test(NAME test_file_utils COMMAND test_file_utils)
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
    
