/*
 *  server.h
 *  XBolo
 *
 *  Created by Robert Chrzanowski on 4/27/09.
 *  Copyright 2009 Robert Chrzanowski. All rights reserved.
 *
 */

#ifndef __SERVER__
#define __SERVER__

#include "bolo.h"
#include "tracker.h"
#include "buf.h"
#include "errchk.h"

#include <stdint.h>
#include <pthread.h>
#include <sys/time.h>

#define TRACKERUPDATESECONDS (60)

struct Server {
  int setup;
  int running;

  /* tracker */
  struct {
    char *hostname;
    in_port_t trackerPort;
    int sock;
    struct sockaddr_in addr;
    char hostplayername[MAXNAME];
    char mapname[TRKMAPNAMELEN];
    uint16_t port;
    void (*callback)(int status);
    struct Buf recvbuf;
    struct Buf sendbuf;
  } tracker;

  /* sockets */
  int listensock;
  int dgramsock;
  /** set when dgramsock is a connected local socket for one player */
  int localdgram;
  int mainpipe[2];
  int threadpipe[2];

  /** server mutex */
  pthread_mutex_t mutex;

  /** chain detonation */
  struct ListNode chains[CHAINTICKS + 1];

  /** flood fill */
  struct ListNode floods[FLOODTICKS + 1];

  /* game info */
  int gametype;
  int timelimit;
  int hiddenmines;
  int passreq;
  char pass[MAXPASS];
  int pauseonplayerexit;
  int allowjoin;
  int pause;

  /** used in domination games */
  int basecontrol;

  /** number of elapsed ticks */
  uint32_t ticks;

  union {
    struct Domination domination;
  } game;
  
  GSTile terrain[WIDTH][WIDTH];

  int npills;
  struct Pill pills[MAX_PILLS];

  int nbases;
  struct Base bases[MAX_BASES];

  int nstarts;
  struct Start starts[MAX_STARTS];

  /* tree growing */
  int growx;
  int growy;
  int growbestof;

  /* joining player data */
  struct {
    int cntlsock;
    struct sockaddr_in addr;
    int disconnect;
    struct Buf recvbuf;
    struct Buf sendbuf;
  } joiningplayer;

  /** player info */
  struct {
    /* connection variables */
    int used;
    int cntlsock;
    struct sockaddr_in addr;
    struct sockaddr_in dgramaddr;

    char name[MAXNAME];
    char host[MAXHOST];
    uint32_t seq;
    uint32_t lastupdate;
    uint16_t alliance;
    Vec2f tank;

    struct Buf recvbuf;
    struct Buf sendbuf;
  } players[MAX_PLAYERS];

  /** banned players list */
  struct ListNode bannedplayers;
} ;

/* Server Messages */

struct SRHangUp {
  uint8_t type;
} ;

struct SRSendMesg {
  uint8_t type;
  uint8_t player;
  uint8_t to;
  /* null terminated string */
} __attribute__((__packed__));

struct SRDamage {
  uint8_t type;
  uint8_t player;
  uint8_t x;
  uint8_t y;
  uint8_t terrain;
} __attribute__((__packed__));

struct SRGrabTrees {
  uint8_t type;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct SRBuild {
  uint8_t type;
  uint8_t x;
  uint8_t y;
  uint8_t terrain;
} __attribute__((__packed__));

struct SRGrow {
  uint8_t type;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct SRFlood {
  uint8_t type;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct SRPlaceMine {
  uint8_t type;
  uint8_t player;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct SRDropMine {
  uint8_t type;
  uint8_t player;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct SRDropBoat {
  uint8_t type;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct SRPlayerJoin {
  uint8_t type;
  uint8_t player;
  char name[MAXNAME];
  char host[MAXHOST];
} __attribute__((__packed__));

struct SRPlayerRejoin {
  uint8_t type;
  uint8_t player;
  char host[MAXHOST];
} __attribute__((__packed__));

struct SRPlayerExit {
  uint8_t type;
  uint8_t player;
} __attribute__((__packed__));

struct SRPlayerDisc {
  uint8_t type;
  uint8_t player;
} __attribute__((__packed__));

struct SRPlayerKick {
  uint8_t type;
  uint8_t player;
} __attribute__((__packed__));

struct SRPlayerBan {
  uint8_t type;
  uint8_t player;
} __attribute__((__packed__));

struct SRRepairPill {
  uint8_t type;
  uint8_t pill;
  uint8_t armour;
} __attribute__((__packed__));

struct SRCoolPill {
  uint8_t type;
  uint8_t pill;
} __attribute__((__packed__));

struct SRCapturePill {
  uint8_t type;
  uint8_t pill;
	uint8_t owner;
} __attribute__((__packed__));

struct SRBuildPill {
  uint8_t type;
  uint8_t pill;
  uint8_t x;
  uint8_t y;
  uint8_t armour;
} __attribute__((__packed__));

struct SRDropPill {
  uint8_t type;
  uint8_t pill;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct SRReplenishBase {
  uint8_t type;
  uint8_t base;
} __attribute__((__packed__));

struct SRCaptureBase {
  uint8_t type;
  uint8_t base;
	uint8_t owner;
} __attribute__((__packed__));

struct SRRefuel {
  uint8_t type;
  uint8_t base;
  uint8_t armour;
  uint8_t shells;
  uint8_t mines;
} __attribute__((__packed__));

struct SRGrabBoat {
  uint8_t type;
  uint8_t player;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct SRMineAck {
  uint8_t type;
  uint8_t success;
} __attribute__((__packed__));

struct SRBuilderAck {
  uint8_t type;
  uint8_t mines;
  uint8_t trees;
  uint8_t pill;
} __attribute__((__packed__));

struct SRSmallBoom {
  uint8_t type;
  uint8_t player;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct SRSuperBoom {
  uint8_t type;
  uint8_t player;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct SRHitTank {
  uint8_t type;
  uint8_t player;
  uint8_t shooter; /* the player whose tank fired, or NEUTRAL for a pillbox */
  uint32_t dir;
} __attribute__((__packed__));

/** The tank of the player who receives this message destroyed the tank of `victim`. */
struct SRKill {
  uint8_t type;
  uint8_t victim;
} __attribute__((__packed__));

struct SRSetAlliance {
  uint8_t type;
  uint8_t player;
  uint16_t alliance;
} __attribute__((__packed__));

struct SRSetName {
  uint8_t type;
  uint8_t player;
  char name[MAXNAME];
} __attribute__((__packed__));

struct SRTimeLimit {
  uint8_t type;
  uint16_t timeremaining;
} __attribute__((__packed__));

struct SRBaseControl {
  uint8_t type;
  uint16_t timeleft;
} __attribute__((__packed__));

struct SRPause {
  uint8_t type;
  uint8_t pause;
} __attribute__((__packed__));

/** structure for banned player list */
struct BannedPlayer {
  char name[MAXNAME];
  struct in_addr sin_addr;
} ;

/**********************/
/* external variables */
/**********************/

extern struct Server server;

/*******************/
/* server routines */
/*******************/

int initserver(void);
int setupserver(
    int initiallypaused, const void *buf, size_t nbytes, uint16_t port,
    const char password[], int timelimit, int hiddenmines, int pauseonplayerexit,
    int gametype, const void *gamedata
  );
/*
 * Sets up a server for a game in the same process as its one player, without
 * a listen socket. dgramsock is the server end of a connected local datagram
 * socket pair. Add the player with serveraddlocalplayer(), and run the game
 * with serverpollio() and servertick() instead of a server thread.
 */
int setupserverlocal(
    int dgramsock, int initiallypaused, const void *buf, size_t nbytes,
    const char password[], int timelimit, int hiddenmines, int pauseonplayerexit,
    int gametype, const void *gamedata
  );

/*
 * Gives the server the server end of a connected local stream socket, as if
 * the server accepted it from its listen socket. The player then joins
 * through serverpollio().
 */
int serveraddlocalplayer(int cntlsock);

int startserverthread(void);
int startserverthreadwithtracker(
    const char trackerhostname[], in_port_t trackerPort, uint16_t port, const char hostplayername[],
    const char mapname[], void (*callback)(int status)
  );
int stopserver(void);
/** simulator hook
 *
 * Builds a wall on the tile (x, y) as a builder would, and sends the change to
 * all players, when the tile can take a wall: grass, road, swamp, crater or
 * rubble. Returns 1 when it built the wall, 0 when the tile cannot take one,
 * and -1 on an error. Use this only in tests. Lock the server first.
 */
int simbuildwall(int x, int y);

int lockserver(void);
int unlockserver(void);

/* results of serverpollio() */
enum {
  kServerIORunning = 0,   /* the game goes on */
  kServerIOStopped,       /* the main thread asked the server to stop */
};

/*
 * Waits up to timeout for I/O on the server sockets and handles the I/O that
 * is ready. Returns one of the kServerIO values, or -1 on error. The server
 * is unlocked on return.
 */
int serverpollio(struct timeval *timeout);

/* runs one game tick of the server; returns 0, or -1 on error */
int servertick(void);

int togglejoinserver(void);
int kickplayer(int player);
int banplayer(int player);
int unbanplayer(int player);

int tiletoterrain(int tile);

int pauseresumeserver(void);
int getservertcpport(void);
int getserverudpport(void);

/* lock server first before calling these */
int getallowjoinserver(void);
void setallowjoinserver(int allowjoin);

int getpauseserver(void);
void pauseserver(void);
void resumeserver(void);

#endif /* __SERVER__ */
