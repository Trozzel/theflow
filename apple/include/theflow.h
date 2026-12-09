#pragma once
// Arguments must be NUL-terminated UTF-8. Free each non-null result exactly once.
char *tf_request(const char *database_path, const char *request_json);
void tf_free(char *response);
