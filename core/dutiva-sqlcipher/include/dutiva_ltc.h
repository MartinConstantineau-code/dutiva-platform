/*
 * The one libtomcrypt configuration for SQLCipher's libtomcrypt provider.
 * Force-included into SQLCipher and every libtomcrypt unit, so struct
 * layouts agree. Mirrors sqlite-wasm-rs's SQLCipher configuration, minus
 * its WebAssembly-only pieces (no file I/O, no clock), plus the operating
 * system's random source.
 */
#ifndef DUTIVA_LTC_H
#define DUTIVA_LTC_H

#define LTC_NOTHING

/* What SQLCipher uses: AES-256-CBC, HMAC-SHA1/256/512, PBKDF2, Fortuna. */
#define LTC_RIJNDAEL
#define LTC_CBC_MODE
#define LTC_SHA1
#define LTC_SHA256
#define LTC_SHA512
#define LTC_HASH_HELPERS
#define LTC_HMAC
#define LTC_FORTUNA
#define LTC_PKCS_5

/* Fortuna's seed: /dev/urandom (Android, Linux, iOS, macOS) or
   CryptGenRandom (Windows). No ANSI_RNG clock-jitter fallback: if the
   system source fails, rng_get_bytes returns nothing and SQLCipher
   refuses to open the database. */
#define LTC_RNG_GET_BYTES
#define LTC_DEVRANDOM
#define LTC_TRY_URANDOM_FIRST

#define LTC_NO_TEST
#define LTC_NO_ASM
#define LTC_NO_MATH
#define LTC_CLEAN_STACK

/* Bad arguments return CRYPT_INVALID_ARG instead of aborting the app. */
#define ARGTYPE 4

#endif
