// archive_compat.m —— 最小 ZIP(STORED) 写入器，替代 libarchive
// 只实现 OWArchive 用到的 API；local header 的 crc/size 在条目收尾时 seek 回填
#include "archive.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <zlib.h>

typedef struct {
    char name[1024];
    uint32_t crc, csize, usize, off, dostime, dosdate, lho;
} OWZEntry;

struct archive_entry {
    char path[1024];
    long long size;
    time_t mtime;
    unsigned int filetype;
    int perm;
};

struct archive {
    FILE *fp;
    char err[256];
    long long pos;
    OWZEntry *ents;
    int nent, cap;
    int closed;
};

static void owz_seterr(struct archive *a, const char *m) {
    if (a) snprintf(a->err, sizeof(a->err), "%s", m ? m : "error");
}

static void owz_dos(time_t t, uint32_t *dt, uint32_t *dd) {
    struct tm tmv;
    if (t <= 0) { *dt = 1 << 5; *dd = (1 << 5) | 1; return; }
    localtime_r(&t, &tmv);
    if (tmv.tm_year < 80) { *dt = 1 << 5; *dd = (1 << 5) | 1; return; }
    *dt = (tmv.tm_hour << 11) | (tmv.tm_min << 5) | (tmv.tm_sec / 2);
    *dd = ((tmv.tm_year - 80) << 9) | ((tmv.tm_mon + 1) << 5) | tmv.tm_mday;
}

static void wr16(FILE *f, uint16_t v) { fputc(v & 0xff, f); fputc((v >> 8) & 0xff, f); }
static void wr32(FILE *f, uint32_t v) { wr16(f, v & 0xffff); wr16(f, (v >> 16) & 0xffff); }

// 回填当前条目 local header 的 crc / csize / usize
static void owz_finalize_cur(struct archive *a) {
    if (!a || !a->fp || a->nent <= 0) return;
    OWZEntry *z = &a->ents[a->nent - 1];
    long long end = a->pos;
    if (fseek(a->fp, (long)(z->lho + 14), SEEK_SET) == 0) {
        wr32(a->fp, z->crc);
        wr32(a->fp, z->csize);
        wr32(a->fp, z->csize);
    }
    fseek(a->fp, (long)end, SEEK_SET);
    a->pos = end;
}

struct archive *archive_write_new(void) {
    struct archive *a = calloc(1, sizeof(*a));
    if (a) { a->cap = 64; a->ents = calloc((size_t)a->cap, sizeof(OWZEntry)); }
    return a;
}

int archive_write_set_format_zip(struct archive *a) { (void)a; return ARCHIVE_OK; }
int archive_write_set_options(struct archive *a, const char *o) { (void)a; (void)o; return ARCHIVE_OK; }

int archive_write_open_filename(struct archive *a, const char *path) {
    if (!a || !path) return ARCHIVE_FAILED;
    a->fp = fopen(path, "wb+");
    if (!a->fp) { owz_seterr(a, "open failed"); return ARCHIVE_FAILED; }
    a->pos = 0;
    return ARCHIVE_OK;
}

struct archive_entry *archive_entry_new(void) {
    struct archive_entry *e = calloc(1, sizeof(*e));
    if (e) { e->perm = 0644; e->filetype = AE_IFREG; }
    return e;
}

void archive_entry_free(struct archive_entry *e) { free(e); }
void archive_entry_set_pathname(struct archive_entry *e, const char *p) {
    if (e && p) snprintf(e->path, sizeof(e->path), "%s", p);
}
void archive_entry_set_filetype(struct archive_entry *e, unsigned int t) { if (e) e->filetype = t; }
void archive_entry_set_perm(struct archive_entry *e, int m) { if (e) e->perm = m; }
void archive_entry_set_size(struct archive_entry *e, long long s) { if (e) e->size = s; }
void archive_entry_set_mtime(struct archive_entry *e, time_t t, long ns) { if (e) { (void)ns; e->mtime = t; } }

int archive_write_header(struct archive *a, struct archive_entry *e) {
    if (!a || !a->fp || !e) return ARCHIVE_FAILED;
    owz_finalize_cur(a);                       // 收尾上一条

    if (a->nent == a->cap) {
        int nc = a->cap * 2;
        OWZEntry *p = realloc(a->ents, (size_t)nc * sizeof(OWZEntry));
        if (!p) { owz_seterr(a, "oom"); return ARCHIVE_FAILED; }
        a->ents = p; a->cap = nc;
    }
    OWZEntry *z = &a->ents[a->nent];
    memset(z, 0, sizeof(*z));
    snprintf(z->name, sizeof(z->name), "%s", e->path);
    z->usize = (uint32_t)(e->size > 0 ? e->size : 0);
    z->crc = (uint32_t)crc32(0L, Z_NULL, 0);
    z->off = (uint32_t)a->pos;
    z->lho = (uint32_t)a->pos;
    owz_dos(e->mtime, &z->dostime, &z->dosdate);

    uint16_t nlen = (uint16_t)strlen(z->name);
    wr32(a->fp, 0x04034b50);
    wr16(a->fp, 20);            // version needed
    wr16(a->fp, 0);             // flags
    wr16(a->fp, 0);             // method = 0 (stored)
    wr16(a->fp, (uint16_t)z->dostime);
    wr16(a->fp, (uint16_t)z->dosdate);
    wr32(a->fp, 0);             // crc   -> 条末回填
    wr32(a->fp, 0);             // csize -> 回填
    wr32(a->fp, 0);             // usize -> 回填
    wr16(a->fp, nlen);
    wr16(a->fp, 0);             // extra
    fwrite(z->name, 1, nlen, a->fp);
    a->pos += 30 + nlen;
    a->nent++;
    return ARCHIVE_OK;
}

ssize_t archive_write_data(struct archive *a, const void *buf, size_t len) {
    if (!a || !a->fp || a->nent <= 0 || !buf) return -1;
    OWZEntry *z = &a->ents[a->nent - 1];
    size_t w = fwrite(buf, 1, len, a->fp);
    z->crc = (uint32_t)crc32(z->crc, (const Bytef *)buf, (uInt)w);
    z->csize += (uint32_t)w;
    z->usize = z->csize;
    a->pos += (long long)w;
    return (ssize_t)w;
}

int archive_write_close(struct archive *a) {
    if (!a || !a->fp) return ARCHIVE_FAILED;
    if (a->closed) return ARCHIVE_OK;
    owz_finalize_cur(a);
    long long cd_start = a->pos;
    for (int i = 0; i < a->nent; i++) {
        OWZEntry *z = &a->ents[i];
        uint16_t nlen = (uint16_t)strlen(z->name);
        wr32(a->fp, 0x02014b50);
        wr16(a->fp, 20); wr16(a->fp, 20);
        wr16(a->fp, 0); wr16(a->fp, 0);
        wr16(a->fp, (uint16_t)z->dostime); wr16(a->fp, (uint16_t)z->dosdate);
        wr32(a->fp, z->crc);
        wr32(a->fp, z->csize);
        wr32(a->fp, z->csize);
        wr16(a->fp, nlen);
        wr16(a->fp, 0); wr16(a->fp, 0); wr16(a->fp, 0); wr16(a->fp, 0);
        wr32(a->fp, 0);
        wr32(a->fp, z->lho);
        fwrite(z->name, 1, nlen, a->fp);
        a->pos += 46 + nlen;
    }
    long long cd_size = a->pos - cd_start;
    wr32(a->fp, 0x06054b50);
    wr16(a->fp, 0); wr16(a->fp, 0);
    wr16(a->fp, (uint16_t)a->nent); wr16(a->fp, (uint16_t)a->nent);
    wr32(a->fp, (uint32_t)cd_size);
    wr32(a->fp, (uint32_t)cd_start);
    wr16(a->fp, 0);
    fflush(a->fp);
    a->closed = 1;
    return ARCHIVE_OK;
}

int archive_write_free(struct archive *a) {
    if (!a) return ARCHIVE_FAILED;
    if (a->fp && !a->closed) archive_write_close(a);
    if (a->fp) fclose(a->fp);
    free(a->ents);
    free(a);
    return ARCHIVE_OK;
}

const char *archive_error_string(struct archive *a) {
    return (a && a->err[0]) ? a->err : "ok";
}