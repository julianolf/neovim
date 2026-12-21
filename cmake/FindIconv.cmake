find_path2(ICONV_INCLUDE_DIR NAMES iconv.h)
find_library2(ICONV_LIBRARY NAMES iconv libiconv)
# A static libiconv (the bundled one on Windows) needs libcharset for locale_charset().
find_library2(ICONV_CHARSET_LIBRARY NAMES charset libcharset)
find_package_handle_standard_args(Iconv DEFAULT_MSG
  ICONV_INCLUDE_DIR)
mark_as_advanced(ICONV_INCLUDE_DIR ICONV_LIBRARY ICONV_CHARSET_LIBRARY)

add_library(iconv INTERFACE)
target_include_directories(iconv SYSTEM BEFORE INTERFACE ${ICONV_INCLUDE_DIR})
if(ICONV_LIBRARY)
  target_link_libraries(iconv INTERFACE ${ICONV_LIBRARY})
endif()
if(ICONV_CHARSET_LIBRARY)
  target_link_libraries(iconv INTERFACE ${ICONV_CHARSET_LIBRARY})
endif()
