/*
 *  bolo.h
 *  XBolo
 *
 *  Created by Robert Chrzanowski on 11/1/04.
 *  Copyright 2004 Robert Chrzanowski. All rights reserved.
 *
 */

#ifndef __BOLO__
#define __BOLO__

#include "vector.h"
#include "rect.h"
#include "list.h"
#include "io.h"
#include "errchk.h"
#include "timing.h"
#include "terrain.h"
#include "tiles.h"
#include "images.h"

#include <stdint.h>
#include <errno.h>

#define CURRENT_MAP_VERSION (1)
#define NET_GAME_VERSION    (3)
#define MAX_PLAYERS         (16)
#define MAX_PILLS           (16)
#define MAX_BASES           (16)
#define MAX_STARTS          (16)
#define MAX_PILL_SPEED      (50)
#define MINE_WIDTH          (10)
#define NET_GAME_IDENT      ("XBOLOGAM")
#define MAP_FILE_IDENT      ("BMAPBOLO")
#define MAP_FILE_IDENT_LEN  (8)
#define NEUTRAL             (0xff)
#define TICKSPERSEC         (50)
#define MAXTICKSPERSHOT     (100)
#define MINTICKSPERSHOT		(6)
#define COOLPILLTICKS       (32)
/* A dead tank explodes this many ticks after its death, and a new tank comes
 * RESPAWN_TICKS after its death, as in Mac Bolo: replay logs show the crater
 * 48 to 50 ticks and the new tank 302 to 308 ticks after the death. */
#define EXPLODETICKS        (49)
/* Each player adds one unit of armour, shells and mines to every base each
 * this many ticks, up to the maximum, so bases refill faster with more
 * players. This follows Mac Bolo, where each player's 1000-tick timer fills
 * every base. */
#define REPLENISHBASETICKS  (1000)
/* A base gives a tank on it 5 armour each REFUELARMOURTICKS, then a shell
 * each REFUELSHELLSTICKS, then a mine each REFUELMINESTICKS, as in Mac Bolo:
 * replay logs on one machine show 50, 8 and 8 ticks. */
#define REFUELARMOURTICKS   (50)
#define REFUELSHELLSTICKS   (8)
#define REFUELMINESTICKS    (8)
#define DRAINTICKS          (15)
#define TICKS_PER_FRAME     (USEC_PER_SEC / TICKSPERSEC)
#define ONBOARD             (0xff)
#define MAXSHELLS           (40)
#define MAXMINES            (40)
#define MAXARMOUR           (40)
#define MAXTREES            (40)
#define MAXNAME             (16)
#define MAXPASS             (32)
#define MAXHOST             (32)
#define CLUPDATEMAXSHELLS   (255)
#define CLUPDATEMAXEXPLOSIONS  (255)
#define RECVMAPBLOCKSIZE    (1024)

#define NOPILL              (0xff)

#define WIDTH               (256)
#define FWIDTH              (256.0)
#define PLANTERWIDTH        (32)  /* must divide width evenly */

/* The speed of tank and pillbox shells, in squares per second: 2 pixels a
 * tick, as in Mac Bolo. */
#define SHELLVEL            (6.25)
/* A pillbox shell starts this far from the centre of the pillbox, in the
 * direction of its flight, and lands PILLSHELLREACH from it, as in Mac Bolo. */
#define PILLSHELLSTART      (0.5)
#define PILLSHELLREACH      (8.5)
/* A pillbox fires at the nearest hostile tank within PILLRANGE squares, but
 * not while MAXPILLSHELLS pillbox shells fly at that tank, as in Mac Bolo. */
#define PILLRANGE           (8.5)
#define MAXPILLSHELLS       (12)

#define SHELLRATE           (4)
#define DRANGE              (TICKSPERSEC / 6.0) /* 1 tile per 12 ticks */
#define MINRANGE            (1.0)
#define MAXRANGE            (7.0)

#define TANKRADIUS          (0.375)
#define BUILDERRADIUS       (0.125)
#define EXPLOSIONRADIUS     (0.5)
#define BOATMAXSPEED        (3.125)  /* squares per second */
#define ROADMAXSPEED		BOATMAXSPEED
#define GRASSMAXSPEED		(2.34375)
#define FORESTMAXSPEED		(1.171875)
#define RUBBLEMAXSPEED		(0.5859375)
#define TICKS_FOR_COMPLETE_STOP (64)
#define ACCEL               (BOATMAXSPEED * TICKSPERSEC / TICKS_FOR_COMPLETE_STOP)  /* squares per second per second */
#define ANGULARACCEL        (12.5663706143592)  /* radians per second per second */
#define BUILDERMAXSPEED     ROADMAXSPEED
/* A new builder drifts down to the tank at 0.12 pixels a tick, as in Mac
 * Bolo. */
#define PARACHUTESPEED      (0.375)
/* The builder walks in forest at this part of its road speed, as in Mac
 * Bolo: 0.46 pixels a tick against 1.0. */
#define BUILDERFORESTFACTOR (0.46)
#define MAXANGULARVELOCITY  (2.5)
/* The turn rate on crater, rubble, swamp and river, in radians per second.
 * Mac Bolo turns 1/16 of a circle there in 24 to 28 ticks, against 8 on
 * road. */
#define ROUGHTURNSPEED      (0.75)
#define PUSHFORCE           (1.5625)
/* A shell knocks a tank back KICKMINPIXELS pixels at full armour and one
 * pixel more for each armour unit of 5 that the tank has lost. The slide
 * loses this part of its speed each tick and stops below KICKMINSPEED
 * squares per second: Mac Bolo replay logs show 57% of the slide in 10 ticks
 * and 90% in 30. */
#define KICKMINPIXELS       (8.0)
#define KICKDECAY           (0.919)
#define KICKMINSPEED        (0.05)

#define BUILDERBUILDTIME	(20)

/* A mine explosion sets off the mines next to it this many ticks later, as
 * in Mac Bolo, where a chain moves one square each 7 to 9 ticks. */
#define CHAINTICKS          (8)
/* A mine takes MINEDAMAGE armour from a tank, or MINEDAMAGENEAR when
 * MINEDAMAGE would kill it, as in Mac Bolo (3 or 2 armour units of 5). */
#define MINEDAMAGE          (15)
#define MINEDAMAGENEAR      (10)
#define FLOODTICKS          (12)
#define RESPAWN_TICKS       (300)
/* The view of a dead tank fills with static from this value of the respawn
 * counter until the new tank comes, as in Mac Bolo: a recording shows the
 * static start 60 ticks after a drowning, which sets the counter to
 * EXPLODETICKS + 1. */
#define DEATHSTATICTICKS    (110)
/* A dead tank with more than this many shells and mines together leaves a
 * superboom, else craters, as in Mac Bolo. A superboom takes
 * SUPERBOOMPILLDAMAGE armour from each pillbox in its four squares. */
#define SUPERBOOMAMMO       (60)
#define SUPERBOOMPILLDAMAGE (4)
#define EXPLOSIONTICKS      (24)

#define MAX_PILL_ARMOUR     (15)

#define FORRESTTREES        (4)
#define ROADTREES           (2)
#define WALLTREES           (2)
#define BOATTREES           (20)
#define PILLTREES           (4)

#define MAX_BASE_ARMOUR     (90)
#define MAX_BASE_SHELLS     (90)
#define MAX_BASE_MINES      (90)
#define MINBASEARMOUR       (5)
/* A hit on a base angers the live pillboxes of its owner and allies whose
 * tile is strictly within 7 tiles of the base's tile, centre to centre:
 * the squared distance in tiles is below this. This follows Mac Bolo. */
#define BASEANGERDIST2      (49)
/* A hostile base with this armour or more stops a tank and a builder. With
 * less, a tank drives onto it and captures it. A base needs 2 armour units of
 * 5 to resist a tank and 1 to resist a shell (BASE_RESIST_TANKS in Mac Bolo's
 * Brain.h). */
#define BASERESISTTANKS     (10)
#define MINBASESHELLS       (1)
#define MINBASEMINES        (1)

#define TREESBESTOF         (4200)  /**< works best if is multiple of TREESPLANTRATE*TICKSPERSEC */
#define TREESPLANTRATE      (10)

/* key masks */
#define ACCELMASK (0x00000001)
#define BRAKEMASK (0x00000002)
#define TURNLMASK (0x00000004)
#define TURNRMASK (0x00000008)
#define LMINEMASK (0x00000010)
#define SHOOTMASK (0x00000020)
#define INCREMASK (0x00000040)
#define DECREMASK (0x00000080)

/* regular expression errors */
#define EREG_OFFSET     (ELAST + 16)                   /* Add this to regualar expression errors */
#define EREG_NOMATCH    (EREG_OFFSET + EREG_NOMATCH)   /* The regexec() function failed to match */
#define EREG_BADPAT     (EREG_OFFSET + EREG_BADPAT)    /* invalid regular expression */
#define EREG_ECOLLATE   (EREG_OFFSET + EREG_ECOLLATE)  /* invalid collating element */
#define EREG_ECTYPE     (EREG_OFFSET + EREG_ECTYPE)    /* invalid character class */
#define EREG_EESCAPE    (EREG_OFFSET + EREG_EESCAPE)   /* `\' applied to unescapable character */
#define EREG_ESUBREG    (EREG_OFFSET + EREG_ESUBREG)   /* invalid backreference number */
#define EREG_EBRACK     (EREG_OFFSET + EREG_EBRACK)    /* brackets `[ ]' not balanced */
#define EREG_EPAREN     (EREG_OFFSET + EREG_EPAREN)    /* parentheses `( )' not balanced */
#define EREG_EBRACE     (EREG_OFFSET + EREG_EBRACE)    /* braces `{ }' not balanced */
#define EREG_BADBR      (EREG_OFFSET + EREG_BADBR)     /* invalid repetition count(s) in `{ }' */
#define EREG_ERANGE     (EREG_OFFSET + EREG_ERANGE)    /* invalid character range in `[ ]' */
#define EREG_ESPACE     (EREG_OFFSET + EREG_ESPACE)    /* ran out of memory */
#define EREG_BADRPT     (EREG_OFFSET + EREG_BADRPT)    /* `?', `*', or `+' operand invalid */
#define EREG_EMPTY      (EREG_OFFSET + EREG_EMPTY)     /* empty (sub)expression */
#define EREG_ASSERT     (EREG_OFFSET + EREG_ASSERT)    /* cannot happen - you found a bug */
#define EREG_INVARG     (EREG_OFFSET + EREG_INVARG)    /* invalid argument, e.g. negative-length string */
#define EREG_ILLSEQ     (EREG_OFFSET + EREG_ILLSEQ)    /* illegal byte sequence (bad multibyte character) */

enum {
  BUILDERNILL = -1,
  BUILDERTREE,
  BUILDERROAD,
  BUILDERWALL,
  BUILDERPILL,
  BUILDERMINE,
} ;

enum {
  MSGEVERYONE,
  MSGALLIES,
  MSGNEARBY,
  MSGGAME,
} ;

/* the text of a chat message is shorter than this number of bytes */
#define MAX_MESSAGE_LENGTH (256)

/* client message types */

enum {
  kHangupClientMessage,
  CLSENDMESG,
  CLDROPBOAT,
  CLDROPPILLS,
  CLDROPMINE,
  CLTOUCH,
  CLGRABTILE,
  CLGRABTREES,
  CLBUILDROAD,
  CLBUILDWALL,
  CLBUILDBOAT,
  CLBUILDPILL,
  CLREPAIRPILL,
  CLPLACEMINE,
  CLDAMAGE,
  CLSMALLBOOM,
  CLSUPERBOOM,
  CLREFUEL,
  CLHITTANK,
  CLSETALLIANCE,
  CLSETNAME,
  CLKILLED,
} ;

/* join messages */
enum {
  kBadVersionJOIN,
  kDisallowJOIN,
  kBadPasswordJOIN,
  kServerFullJOIN,
  kServerTimeLimitReachedJOIN,
  kBannedPlayerJOIN,
  kSendingPreambleJOIN,
} ;

/* server messages */

enum {
  SRPLAYERJOIN,
  SRPLAYERREJOIN,
  SRPLAYEREXIT,
  SRPLAYERDISC,
  SRPLAYERKICK,
  SRPLAYERBAN,
  SRHANGUP,  // not used
  SRSENDMESG,
  SRDAMAGE,
  SRGRABTREES,
  SRBUILD,
  SRGROW,
  SRFLOOD,
  SRPLACEMINE,
  SRDROPMINE,
  SRDROPBOAT,
  SRREPAIRPILL,
  SRCOOLPILL,
  SRCAPTUREPILL,
  SRBUILDPILL,
  SRDROPPILL,
  SRREPLENISHBASE,
  SRCAPTUREBASE,
  SRREFUEL,
  SRGRABBOAT,
  SRMINEACK,
  SRBUILDERACK,
  SRSMALLBOOM,
  SRSUPERBOOM,
  SRHITTANK,
  SRSETALLIANCE,
  SRTIMELIMIT,
  SRBASECONTROL,
  SRPAUSE,
  SRSETNAME,
  SRKILL,
} ;

/* join status */
enum {
  kJoinRESOLVING,
  kJoinCONNECTING,
  kJoinSENDJOIN,
  kJoinRECVPREAMBLE,
  kJoinRECVMAP,
  kJoinSUCCESS,
  /* errors */

  /* dns errors */
  kJoinEHOSTNOTFOUND,
  kJoinEHOSTNORECOVERY,
  kJoinEHOSTNODATA,

  /* connecion errors */
  kJoinETIMEOUT,
  kJoinECONNREFUSED,
  kJoinENETUNREACH,
  kJoinEHOSTUNREACH,

  /* other errors */
  kJoinEBADVERSION,
  kJoinEDISALLOW,
  kJoinEBADPASS,
  kJoinESERVERFULL,
  kJoinETIMELIMIT,
  kJoinEBANNEDPLAYER,

  /* server errors */
  kJoinESERVERERROR,
  kJoinECONNRESET,
} ;

/* register tracker status */
enum {
  kRegisterRESOLVING,
  kRegisterCONNECTING,
  kRegisterSENDINGDATA,
  kRegisterTESTINGTCP,
  kRegisterTESTINGUDP,
  kRegisterSUCCESS,

  /* dns errors */
  kRegisterEHOSTNOTFOUND,
  kRegisterEHOSTNORECOVERY,
  kRegisterEHOSTNODATA,

  /* connection errors */
  kRegisterETIMEOUT,
  kRegisterECONNREFUSED,
  kRegisterEHOSTDOWN,
  kRegisterEHOSTUNREACH,

  kRegisterEBADVERSION,
  kRegisterETCPCLOSED,
  kRegisterEUDPCLOSED,

  kRegisterECONNRESET,
} ;

enum {
  kGetListTrackerRESOLVING,
  kGetListTrackerCONNECTING,
  kGetListTrackerREGISTERING,
  kGetListTrackerGETTINGLIST,
  kGetListTrackerSUCCESS,

  /* dns errors */
  kGetListTrackerEHOSTNOTFOUND,
  kGetListTrackerEHOSTNORECOVERY,
  kGetListTrackerEHOSTNODATA,

  /* connection errors */
  kGetListTrackerECONNABORTED,
  kGetListTrackerETIMEOUT,
  kGetListTrackerECONNREFUSED,
  kGetListTrackerEHOSTDOWN,
  kGetListTrackerEHOSTUNREACH,
  kGetListTrackerEPIPE,

  /* version error */
  kGetListTrackerEBADVERSION,
} ;

/* game types */
enum {
  kDominationGameType = 0,
  kCTFGameType,
  kKOTHGameType,
  kBallGameType,
  kBodyGameType,
} ;

/* domination types */
enum {
  kOpenGame = 0,
  kTournamentGame,
  kStrictGame,
} ;

/* udp updates */
enum {
  kTankDead = 0,
  kTankFireball,
  kTankOnBoat,
  kTankNormal,
} ;

/* builder status */

enum {
  kBuilderReady = 0,
  kBuilderGoto,
  kBuilderWork,
  kBuilderWait,
  kBuilderReturn,
  kBuilderParachute,
} ;

/* builder tasks */

enum {
  kBuilderDoNothing,
  kBuilderGetTree,
  kBuilderBuildRoad,
  kBuilderBuildWall,
  kBuilderBuildBoat,
  kBuilderBuildPill,
  kBuilderRepairPill,
  kBuilderPlaceMine,
} ;

/* sounds */

enum {
  kBubblesSound,
  kBuildSound,
  kBuilderDeathSound,
  kExplosionSound,
  kFarBuildSound,
  kFarBuilderDeathSound,
  kFarExplosionSound,
  kFarHitTankSound,
  kFarHitTerrainSound,
  kFarHitTreeSound,
  kFarShotSound,
  kFarSinkSound,
  kFarSuperBoomSound,
  kFarTreeSound,
  kHitTankSound,
  kHitTerrainSound,
  kHitTreeSound,
  kMineSound,
  kMsgReceivedSound,
  kPillShotSound,
  kSinkSound,
  kSuperBoomSound,
  kTankShotSound,
  kTreeSound
} ;

/* shared data structures */

struct Pill {
	int x;
	int y;
	int owner;
	int armour;
	int speed;
  int counter;
} ;

struct Base {
	int x;
	int y;
	int owner;
	int armour;
	int shells;
	int mines;
  int counter;
} ;

struct Start {
	int x;
	int y;
	int dir;
} ;

struct Shell {
  int owner;
  Vec2f point;
  int boat;
  int pill;
  /* The square of the pillbox that fired the shell, when pill is set. The
   * shell passes through that square, as in Mac Bolo, because it starts
   * inside it at most angles. */
  GSPoint pillsquare;
  float dir;
  float range;
} ;

struct Explosion {
  Vec2f point;
  int counter;
} ;

struct Domination {
  int type;
  int basecontrol;
} ;

struct JOIN_Preamble {
  uint8_t ident[8];  /**< "XBOLOGAM" */
  uint8_t version;   /**< currently 0 */
  char name[MAXNAME];   /**< NULL terminated name */
  char pass[MAXPASS];   /**< NULL terminated password */
} __attribute__((__packed__));

/*
 * Runningbolo() returns true if there is a game in progress.
 */
 
int allowjoinserver(void);

/*!
 * Initbolo() needs to be called once to initialize bolo.  Returns 0 on
 * success or -1 on failure and sets errno.
 */
int initbolo(
    void (*setplayerstatusfunc)(int player),
    void (*setpillstatusfunc)(int pill),
    void (*setbasestatusfunc)(int base),
    void (*settankstatusfunc)(void),
    void (*playsound)(int sound),
    void (*printmessagefunc)(int type, const char *text),
    void (*joinprogress)(int statuscode, float scale),
    void (*clientloopupdate)(void)
  );

/*
 * Closegame() closes the game and releases all game resources.
 * Returns 0 on success -1 on failure and sets errno.
 */

void pauseresumegame(void);
void togglejoingame(void);

int listtracker(
    const char trackerhostname[], in_port_t port, struct ListNode *node,
    void(*trackerprogress)(int statuscode)
  );

void stoptracker(void);

/*
 * Calcvis() returns a value between 0.0 and 1.0 based on how visible it is.
 */

float fogvis(Vec2f v);
float forestvis(Vec2f v);
float calcvis(Vec2f v);

/*
 * Foresthidden() returns 1 when a tank at v is hidden in forest: every tile
 * within 9/16 of a tile of v, measured on each axis, is forest. That is the
 * tank's 16-pixel box and one pixel more. A pillbox does not fire at a hidden
 * tank. This follows Mac Bolo, as measured in its replay logs.
 */
int foresthidden(Vec2f v);

float vec2dir(Vec2f v);
Vec2f dir2vec(float f);


struct BOLO_Preamble {
  uint8_t ident[8];  /**< "XBOLOGAM" */
  uint8_t version;   /**< currently 0 */
  uint8_t player;    /**< your player id */
  uint8_t hiddenmines;
  uint8_t pause;
  uint8_t gametype;
  
  union BOLO_GameType {
    struct BOLO_GameType_Domination {
      uint8_t type;
      uint8_t basecontrol;
    } domination;
  } __attribute__((__packed__)) game;
  
  struct BOLO_Player {
    uint8_t used;
    uint8_t connected;
    uint32_t seq;
    uint8_t name[MAXNAME];
    uint8_t host[MAXHOST];
    uint16_t alliance;
  } __attribute__((__packed__)) players[MAX_PLAYERS];
  uint32_t maplen;   /**< the map length */
} __attribute__((__packed__));


#ifndef MIN
#define MIN(x, y) (((x) < (y)) ? (x) : (y))
#endif

#ifndef MAX
#define MAX(x, y) (((x) > (y)) ? (x) : (y))
#endif

#endif  /* __BOLO__ */
