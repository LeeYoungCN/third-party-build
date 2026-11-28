# cJSON 兼容 shim（旧消费方会直接 include 本文件）。
#
# 等价于 include 同目录的 third_lib.cmake：根目录定位、预设推断、find_library 建 target
# 都只维护那一份，这里不再自己拼 CJSON_PATH/CJSON_INC_PATH/CJSON_LIB_PATH。
#
# 新代码建议直接用 third_lib.cmake：
#   include(<third_party>/cmake/third_lib.cmake)
#   third_lib_add_package(cjson)          # 或 third_lib_add_packages()
#   target_link_libraries(app PRIVATE third_lib::cjson)
#
# 旧用法仍然可用：include(<prefix>/cmake/cjson.cmake) 后直接读 CJSON_INC_PATH / CJSON_LIB_PATH。
include_guard(GLOBAL)

# 本文件安装在 <prefix>/cmake/ 下，未显式给根目录时默认取上一级。
# 注意不要为了找 cjson 去改写消费方的 CMAKE_THIRD_PARTY_PATH（origin 等也在用这个名字），
# third_lib.cmake 内部会在定位到最终预设目录后自行设置该变量。
if (NOT DEFINED THIRD_LIB_ROOT)
    get_filename_component(THIRD_LIB_ROOT "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
endif()

include("${CMAKE_CURRENT_LIST_DIR}/third_lib.cmake")
