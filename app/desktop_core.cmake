# Package the same FRB library alongside the Flutter desktop runner.
find_program(MODORI_CARGO cargo REQUIRED)
get_filename_component(MODORI_ROOT "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
add_custom_target(modori_core ALL
  COMMAND "${MODORI_CARGO}" build --locked --release -p modori-core
  WORKING_DIRECTORY "${MODORI_ROOT}" VERBATIM)
add_dependencies(${BINARY_NAME} modori_core)
install(FILES "${MODORI_ROOT}/target/release/${CMAKE_SHARED_LIBRARY_PREFIX}modori_core${CMAKE_SHARED_LIBRARY_SUFFIX}"
  DESTINATION "${INSTALL_BUNDLE_LIB_DIR}" COMPONENT Runtime)
