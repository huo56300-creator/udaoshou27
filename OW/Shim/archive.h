// archive.h —— 兼容层声明（实现见 archive_compat.m，STORED zip）
#ifndef OW_SHIM_ARCHIVE_H
#define OW_SHIM_ARCHIVE_H
#include <sys/types.h>
#include <sys/stat.h>
#include <time.h>

#ifdef __cplusplus
extern "C" {
#endif

struct archive;
struct archive_entry;

#define ARCHIVE_OK      0
#define ARCHIVE_FAILED -1

#ifndef AE_IFREG
#define AE_IFREG 0100000
#endif
#ifndef AE_IFDIR
#define AE_IFDIR 0040000
#endif

struct archive *archive_write_new(void);
int  archive_write_set_format_zip(struct archive *);
int  archive_write_set_options(struct archive *, const char *);
int  archive_write_open_filename(struct archive *, const char *);
int  archive_write_header(struct archive *, struct archive_entry *);
ssize_t archive_write_data(struct archive *, const void *, size_t);
int  archive_write_close(struct archive *);
int  archive_write_free(struct archive *);
const char *archive_error_string(struct archive *);

struct archive_entry *archive_entry_new(void);
void archive_entry_free(struct archive_entry *);
void archive_entry_set_pathname(struct archive_entry *, const char *);
void archive_entry_set_filetype(struct archive_entry *, unsigned int);
void archive_entry_set_perm(struct archive_entry *, int);
void archive_entry_set_size(struct archive_entry *, long long);
void archive_entry_set_mtime(struct archive_entry *, time_t, long);

#ifdef __cplusplus
}
#endif
#endif
