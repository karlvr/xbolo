/*
 *  client.h
 *  XBolo
 *
 *  Created by Robert Chrzanowski on 4/27/09.
 *  Copyright 2009 Robert Chrzanowski. All rights reserved.
 *
 */

#ifndef __CLIENT__
#define __CLIENT__

#include "bolo.h"
#include "buf.h"

#include <stdint.h>
#include <netinet/in.h>
#include <sys/time.h>

/** the number of received chat messages that the client keeps */
#define MAXCHATHISTORY (32)

/** the longest chat message text that the client keeps, with the terminator */
#define MAXCHATTEXT (MAX_MESSAGE_LENGTH)

/** a chat message that the client received from a player */
struct ChatMessage {
  int player;              /**< the player who sent the message */
  int to;                  /**< MSGEVERYONE, MSGALLIES or MSGNEARBY */
  char text[MAXCHATTEXT];  /**< UTF-8 text, cut to fit */
} ;

/**
 * The last MAXCHATHISTORY chat messages that the client received. Message n,
 * counted from 0 since the client started, is at messages[n%MAXCHATHISTORY].
 */
struct ChatHistory {
  struct ChatMessage messages[MAXCHATHISTORY];
  uint32_t count;          /**< the number of messages received */
} ;

struct Client {
  /** hostname of the server */
  char *hostname;

  /** set when the client uses connected local sockets and not the network */
  int local;

  /* data that should not be accessed from main thread witout a lock */
  
  int pause;

  int mainpipe[2];
  int threadpipe[2];

  int hiddenmines;
  int gametype;

  struct Buf sendbuf;
  struct Buf recvbuf;

  union {
    struct Domination domination;
  } game;

  /** number of elapsed ticks */
  int timelimitreached;
  int basecontrolreached;

  char name[MAXNAME];

  int passreq;
  char pass[MAXPASS];

  int npills;
  struct Pill pills[MAX_PILLS];

  int nbases;
  struct Base bases[MAX_BASES];

  int nstarts;
  struct Start starts[MAX_STARTS];

  GSTile terrain[WIDTH][WIDTH];
  GSTile seentiles[WIDTH][WIDTH];
  GSImage images[WIDTH][WIDTH];
  int fog[WIDTH][WIDTH];

  struct {
    int used;
    int connected;
    char name[MAXNAME];
    char host[MAXHOST];
    int32_t seq;
    int lastupdate;
    int dead;
    int boat;
    Vec2f tank;
    float dir;
    float speed;
    float turnspeed;

    float kickdir;
    float kickspeed;

    /* builder */
    int builderstatus;
    Vec2f builder;
    GSPoint buildertarget;
    int builderwait;

    /* other */
    uint16_t alliance;
    int32_t inputflags;
    struct ListNode shells;
    struct ListNode explosions;
  } players[MAX_PLAYERS];

  /** player id */
  int player;

  /* respawn counter */
  int respawncounter;
  int spawned;

  /** set when terrain or the shore stopped the local tank on the last tick */
  int obstructed;

  /** shell firing counter */
  int shellcounter;

  /** range of shells fired */
  float range;

  /* refueling */
  int refueling;
  int refuelingbase;
  int refuelingcounter;

  /** river drain */
  int draincounter;

  /* resources */
  int armour;
  int shells;
  int mines;
  int trees;

  /* player stats */
  int kills;
  int deaths;

  /* builder */
//  int nextbuildertask;
  int nextbuildercommand;
  GSPoint nextbuildertarget;
  int buildertask;
  int buildermines;
  int buildertrees;
  int builderpill;

  /* sounds */
  int tankshotsound;
  int pillshotsound;
  int sinksound;
  int builderdeathsound;

  /** chat messages from players, for robots */
  struct ChatHistory chat;

  /** list of explosions */
  struct ListNode explosions;

  /** changed tiles */
  struct ListNode changedtiles;

  /** server address and sockets */
  struct sockaddr_in srvaddr;
  int cntlsock;
  int dgramsock;

  /* call backs */
  void (*setplayerstatus)(int player);
  void (*setpillstatus)(int pill);
  void (*setbasestatus)(int base);
  void (*settankstatus)(void);
  void (*playsound)(int sound);
  void (*printmessage)(int type, const char *text);
  void (*joinprogress)(int statuscode, float scale);
  void (*loopupdate)(void);
} ;

/* Client Messages */
struct CLHangUp {
  uint8_t type;
} __attribute__((__packed__));

struct CLSendMesg {
  uint8_t type;
  uint8_t to;
  int16_t mask;
  /* null terminated string */
} __attribute__((__packed__));

struct CLDropBoat {
  uint8_t type;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct CLDropPills {
  uint8_t type;
  uint32_t x;
  uint32_t y;
  uint16_t pills;
} __attribute__((__packed__));

struct CLDropMine {
  uint8_t type;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct CLTouch {
  uint8_t type;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct CLGrabTile {
  uint8_t type;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct CLGrabTrees {
  uint8_t type;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct CLBuildRoad {
  uint8_t type;
  uint8_t x;
  uint8_t y;
  uint8_t trees;
} __attribute__((__packed__));

struct CLBuildWall {
  uint8_t type;
  uint8_t x;
  uint8_t y;
  uint8_t trees;
} __attribute__((__packed__));

struct CLBuildBoat {
  uint8_t type;
  uint8_t x;
  uint8_t y;
  uint8_t trees;
} __attribute__((__packed__));

struct CLBuildPill {
  uint8_t type;
  uint8_t x;
  uint8_t y;
  uint8_t trees;
  uint8_t pill;
} __attribute__((__packed__));

struct CLRepairPill {
  uint8_t type;
  uint8_t x;
  uint8_t y;
  uint8_t trees;
} __attribute__((__packed__));

struct CLPlaceMine {
  uint8_t type;
  uint8_t x;
  uint8_t y;
  uint8_t mines;
} __attribute__((__packed__));

struct CLDamage {
  uint8_t type;
  uint8_t x;
  uint8_t y;
  uint8_t boat;
} __attribute__((__packed__));

struct CLSmallBoom {
  uint8_t type;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct CLSuperBoom {
  uint8_t type;
  uint8_t x;
  uint8_t y;
} __attribute__((__packed__));

struct CLRefuel {
  uint8_t type;
  uint8_t base;
  uint8_t armour;
  uint8_t shells;
  uint8_t mines;
} __attribute__((__packed__));

struct CLHitTank {
  uint8_t type;
  uint8_t player;
  uint8_t pill; /* 1 when a pillbox fired the shell */
  uint32_t dir;
} __attribute__((__packed__));

struct CLSetAlliance {
  uint8_t type;
  uint16_t alliance;
} __attribute__((__packed__));

struct CLSetName {
  uint8_t type;
  char name[MAXNAME];
} __attribute__((__packed__));

/** The sender's tank died from a shell that the tank of `killer` fired. */
struct CLKilled {
  uint8_t type;
  uint8_t killer;
} __attribute__((__packed__));

struct CLUpdateShell {
  uint8_t owner;
  uint16_t shellx;
  uint16_t shelly;
  uint8_t boat;
  uint8_t pill;
  uint8_t shelldir;
  uint16_t range;
} __attribute__((__packed__));

struct CLUpdateExplosion {
  uint16_t explosionx;
  uint16_t explosiony;
  uint8_t tile;
  uint8_t counter;
} __attribute__((__packed__));

struct CLUpdate {
  /** header */
  struct CLUpdateHeader {
    uint8_t player;
    int32_t seq[MAX_PLAYERS];
    uint8_t tankstatus;
    uint32_t tankx;
    uint32_t tanky;
    uint32_t tankspeed;
    uint32_t tankturnspeed;
    uint32_t tankkickdir;
    uint32_t tankkickspeed;
    uint8_t tankdir;
    uint8_t builderstatus;
    uint32_t builderx;
    uint32_t buildery;
    uint8_t buildertargetx;
    uint8_t buildertargety;
    uint8_t builderwait;
    int32_t inputflags;
    uint8_t tankshotsound;
    uint8_t pillshotsound;
    uint8_t sinksound;
    uint8_t builderdeathsound;
    uint8_t nshells;
    uint8_t nexplosions;
  } __attribute__((__packed__)) hdr;
  uint8_t buf[CLUPDATEMAXSHELLS*sizeof(struct CLUpdateShell) + CLUPDATEMAXEXPLOSIONS*sizeof(struct CLUpdateExplosion)];
} __attribute__((__packed__));

/** call once during program startup to setup callbacks */
int initclient(void (*setplayerstatusfunc)(int player), void (*setpillstatusfunc)(int pill), void (*setbasestatusfunc)(int base), void (*settankstatusfunc)(void), void (*playsound)(int sound), void (*printmessagefunc)(int type, const char *text), void (*joinprogress)(int statuscode, float scale), void (*loopupdate)(void));

/** call to start running client */
int startclient(const char *hostname, uint16_t tcpport, const char playername[], const char password[]);

/**
 * Prepares the client for a game in the same process as the server, through
 * connected local sockets: cntlsock is a stream socket and dgramsock is a
 * datagram socket. It does not start a thread: the caller joins with
 * joinclientlocal() and then runs the game with clientpollio() and
 * clienttick().
 */
int startclientlocal(int cntlsock, int dgramsock, const char playername[], const char password[]);

/**
 * Joins the game through the local sockets of startclientlocal(). It blocks
 * until the join completes, so call it on a thread while the server handles
 * its I/O. Returns 0 when the client joined, 1 when the client was stopped,
 * and -1 on error.
 */
int joinclientlocal(void);

/** call to stop running client */
int stopclient(void);

/** results of clientpollio() */
enum {
  kClientIORunning = 0,   /**< the game goes on */
  kClientIOStopped,       /**< the main thread asked the client to stop */
  kClientIODisconnected,  /**< the connection to the server ended */
};

/**
 * Waits up to timeout for I/O on the client sockets and handles the I/O that
 * is ready. Returns one of the kClientIO values, or -1 on error. The client
 * is unlocked on return.
 */
int clientpollio(struct timeval *timeout);

/** runs one game tick of the client; returns 0, or -1 on error */
int clienttick(void);

/**
 * Handles the messages that the client received during the join but has not
 * handled yet. Call this once after the join, before the first tick.
 */
int clientrecvpending(void);

/** simulator hook
 *
 * Kills the builder of the local player as a shell would: it drops a carried
 * pillbox, and a new builder comes back by parachute to the tile of the tank.
 * Use this only in tests. Lock the client first.
 */
int simkillbuilder(void);

/* used to lock struct Client client for reading */
int lockclient(void);
int unlockclient(void);

/** keyboard events
 *
 * Presses the keys in mask when set is not 0, and releases them when set is 0.
 * Does nothing when this client does not have a player in a game.
 *
 * Locks the client, so do not call it while you have the client lock.
 */
int keyevent(int mask, int set);

/** builder commands
 *
 * Does nothing when this client does not have a player in a game. Call it with
 * the client locked.
 */
void buildercommand(int type, GSPoint p);

/** alliance requests
 *
 * Asks the players in the withplayers mask for an alliance, or leaves the
 * alliance with them. Both return 0, and do nothing, when this client does not
 * have a player in a game. Call them with the client locked.
 */
int requestalliance(uint16_t withplayers);
int leavealliance(uint16_t withplayers);

/**
 Asks the server to change the name of the player of this client during a game.
 The server tells every player the resulting name, and the name stays the same when
 another player in the game already has it or when the name is empty.
 Call this with the client lock held. It does nothing when there is no player.
 */
int requestname(const char *name);

/** alliance tests
 *
 * testalliance returns true when p1 and p2 are allies. requestedalliance returns
 * true when p1 has asked p2 for an alliance. Both return false when p1 or p2 is
 * not a player number, for example NEUTRAL.
 */
int testalliance(int p1, int p2);
int requestedalliance(int p1, int p2);

/** chat messages
 *
 * Returns 0, and sends nothing, when this client does not have a player in a
 * game. Locks the client, so do not call it while you have the client lock.
 */
int sendmessage(const char *text, int to);

/** called when the view has been updated */
void clearchangedtiles(void);

/** Moves the local tank to `position` and turns it to `dir` (radians), and
 *  moves its view with it, as if the tank had spawned there. Use this to put a
 *  tank at a chosen place after the join. Call it with the client locked, and
 *  not while the tank is dead. */
int relocatetank(Vec2f position, float dir);

/** Returns the ticks for which the view of this client's dead tank has shown
 *  static, or 0 when the view does not show static. Call it with the client
 *  locked. */
int deathstaticticks(void);

/**
 * Returns the step, 0 to 15, of the direction that a tank with the angle
 * dir moves in. Each step is kPif/8 counterclockwise from east.
 */
int headingfordir(float dir);

/**
 * Returns true when the gun of the local tank has reloaded, so the tank can
 * fire if it has shells. Call this with the client locked.
 */
int gunreloaded(void);

/** set when client is running */
extern int client_running;

/** client data */
extern struct Client client;

#endif  /* __CLIENT__ */
