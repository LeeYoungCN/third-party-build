// 消费端冒烟测试：只用交付包的公开 API（cjson / sqlite3 / gtest），
// 交付目录定位、头文件、导入库、运行时 dll 任何一环不对都会在这里暴露。
#include <cjson/cJSON.h>
#include <gtest/gtest.h>
#include <sqlite3.h>

#include <cstdio>

TEST(ThirdPartyBuildSmoke, cjson) {
    cJSON *root = cJSON_Parse(R"({"ok":1})");
    ASSERT_NE(root, nullptr) << "cJSON_Parse failed";
    const cJSON *ok = cJSON_GetObjectItemCaseSensitive(root, "ok");
    ASSERT_NE(ok, nullptr);
    ASSERT_TRUE(cJSON_IsNumber(ok));
    EXPECT_EQ(ok->valueint, 1);
    cJSON_Delete(root);
}

TEST(ThirdPartyBuildSmoke, sqlite3) {
    sqlite3 *db = nullptr;
    ASSERT_EQ(sqlite3_open(":memory:", &db), SQLITE_OK);
    ASSERT_EQ(sqlite3_exec(db, "create table t(v integer)", nullptr, nullptr, nullptr), SQLITE_OK);
    ASSERT_EQ(sqlite3_exec(db, "insert into t values(42)", nullptr, nullptr, nullptr), SQLITE_OK);

    sqlite3_stmt *stmt = nullptr;
    ASSERT_EQ(sqlite3_prepare_v2(db, "select v from t", -1, &stmt, nullptr), SQLITE_OK);
    ASSERT_EQ(sqlite3_step(stmt), SQLITE_ROW);
    EXPECT_EQ(sqlite3_column_int(stmt, 0), 42);
    sqlite3_finalize(stmt);
    sqlite3_close(db);

    std::printf("sqlite3 %s\n", sqlite3_libversion());
}
