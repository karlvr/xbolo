/* BoloAccessors.h - Inline C accessor functions for fixed-size arrays in C structs.
 * Swift imports C fixed-size arrays as tuples, which cannot be subscripted
 * with a variable index. These inline functions provide safe subscript access.
 */

#ifndef BoloAccessors_h
#define BoloAccessors_h

#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>

#include "bolo.h"
#include "client.h"
#include "server.h"

/* Client player accessors */
static inline int client_player_connected(int i) { return client.players[i].connected; }
static inline uint32_t client_player_seq(int i) { return client.players[i].seq; }
static inline uint32_t client_player_lastupdate(int i) { return client.players[i].lastupdate; }
static inline uint16_t client_player_alliance(int i) { return client.players[i].alliance; }
static inline const char* client_player_name(int i) { return client.players[i].name; }
static inline Vec2f client_player_tank(int i) { return client.players[i].tank; }
static inline Vec2f client_player_builder(int i) { return client.players[i].builder; }
static inline int client_player_builderstatus(int i) { return client.players[i].builderstatus; }

/* Client pill accessors */
static inline int client_pill_armour(int i) { return client.pills[i].armour; }
static inline int client_pill_owner(int i) { return client.pills[i].owner; }

/* Client base accessors */
static inline int client_base_owner(int i) { return client.bases[i].owner; }
static inline int client_base_armour(int i) { return client.bases[i].armour; }
static inline int client_base_shells(int i) { return client.bases[i].shells; }
static inline int client_base_mines(int i) { return client.bases[i].mines; }
static inline int client_base_x(int i) { return client.bases[i].x; }
static inline int client_base_y(int i) { return client.bases[i].y; }

/* Server player accessors */
static inline int server_player_cntlsock(int i) { return server.players[i].cntlsock; }
static inline const char* server_player_name(int i) { return server.players[i].name; }
static inline struct sockaddr_in server_player_addr(int i) { return server.players[i].addr; }

/* Vector math wrappers - the originals are macros/static inline and not imported to Swift */
static inline Vec2f swift_make2f(float x, float y) { return make2f(x, y); }
static inline Vec2f swift_sub2f(Vec2f v1, Vec2f v2) { return sub2f(v1, v2); }
static inline Vec2f swift_add2f(Vec2f v1, Vec2f v2) { return add2f(v1, v2); }
static inline Vec2f swift_mul2f(Vec2f v, float s) { return mul2f(v, s); }
static inline float swift_mag2f(Vec2f v) { return mag2f(v); }

#endif /* BoloAccessors_h */
