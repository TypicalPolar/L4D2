/*
 * Survivor Chat Select 2.0.0
 * Based on Survivor Chat Character Select Menu 1.6.4 (mi123645, DeathChaos25, Cookie, Merudo, Huckster).
 *   https://forums.alliedmods.net/showthread.php?t=107121
 * Get-up animation table: LuxLuma (L4D2_Adrenaline_Recovery), via umlka's survivor_chat_select 1.8.6.
 *
 * Changes from 1.6.x:
 *  - Weapons are swapped for a fresh copy only after the copy is confirmed in the player's hands. The original is
 *    deleted last and is put back if anything goes wrong.
 *  - The remembered character is applied after the game has finished handing gear back, and only if it differs.
 *  - No changes while down, hanging, pinned, getting up, healing, reviving, throwing, reloading or carrying.
 *  - Gear logging: addons/sourcemod/logs/scs_gear_YYYYMMDD.log. Search it for "ALERT".
 * Settings: cfg/sourcemod/l4dscs.cfg. Saved characters (cookies) are the same as in 1.6.x.
 */
#pragma semicolon 1
#pragma newdecls required
#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <clientprefs>
#undef REQUIRE_PLUGIN
#include <adminmenu>
#define REQUIRE_PLUGIN
#include <left4dhooks>

#define PLUGIN_VERSION "2.0.0"
#define TAG "\x01[\x04SCS\x01]"
#define MAXENT 2048
#define APPLY_TRIES 240		// 0.5 s apart

static const char g_sName[8][] = {"Nick", "Rochelle", "Coach", "Ellis", "Bill", "Zoey", "Francis", "Louis"};
static const char g_sModel[8][] = {
	"models/survivors/survivor_gambler.mdl", "models/survivors/survivor_producer.mdl",
	"models/survivors/survivor_coach.mdl", "models/survivors/survivor_mechanic.mdl",
	"models/survivors/survivor_namvet.mdl", "models/survivors/survivor_teenangst.mdl",
	"models/survivors/survivor_biker.mdl", "models/survivors/survivor_manager.mdl" };

TopMenu g_hTopMenu;
ConVar g_cvAdmins, g_cvBots, g_cvCookies, g_cvZoey, g_cvLog, g_cvRefresh;
Cookie g_ckId, g_ckModel;
int g_iTarget[MAXPLAYERS + 1];			// admin menu: userid being changed
Handle g_hApply[MAXPLAYERS + 1];
int g_iTries[MAXPLAYERS + 1];
bool g_bTold[MAXPLAYERS + 1];

#if defined SCS_TEST
bool g_bFail;
#endif
// logging state
char g_sCtx[MAXPLAYERS + 1][24];		// what is happening to this player right now
int g_iOwner[MAXENT + 1];				// userid that last equipped this weapon
int g_iLastPri[MAXPLAYERS + 1];			// entity reference of the primary seen last
char g_sLastPri[MAXPLAYERS + 1][32];
char g_sWhy[MAXPLAYERS + 1][64];		// last known reason the primary went away
float g_fWhy[MAXPLAYERS + 1];
StringMap g_smBefore;					// userid -> primary at chapter end ("-" = none)
bool g_bTransition, g_bAfterTransition, g_bEnding;
float g_fMapStart;
int g_iRound;

public Plugin myinfo = {
	name = "Survivor Chat Select", author = "mi123645, DeathChaos25, Cookie, Merudo, Huckster; reworked 2026",
	description = "Choose a survivor by chat or menu. Remembers the choice and logs gear changes.",
	version = PLUGIN_VERSION, url = "https://forums.alliedmods.net/showthread.php?t=107121" };

public void OnPluginStart()
{
	g_ckId = new Cookie("Player_Character", "Player's default character ID.", CookieAccess_Protected);
	g_ckModel = new Cookie("Player_Model", "Player's default character model.", CookieAccess_Protected);

	char cmd[24];
	for (int i = 0; i < 8; i++)
	{
		Format(cmd, sizeof cmd, "sm_%s", g_sName[i]);
		StrLower(cmd);
		RegConsoleCmd(cmd, CmdCharacter, "Changes your survivor character");
		cmd[4] = '\0';
		RegConsoleCmd(cmd, CmdCharacter, "Changes your survivor character");
	}
	RegConsoleCmd("sm_csm", CmdMenu, "Opens the character menu");
	RegAdminCmd("sm_csc", CmdAdminMenu, ADMFLAG_ROOT, "Opens a menu to change another player's character");
	RegAdminCmd("sm_scs", CmdAdminMenu, ADMFLAG_ROOT, "Opens a menu to change another player's character");
	RegAdminCmd("sm_scs_gear", CmdGear, ADMFLAG_ROOT, "Writes everyone's gear to the gear log");

	g_cvAdmins = CreateConVar("l4d_csm_admins_only", "0", "Changes access to the sm_csm command. 1 = Admin access only.", _, true, 0.0, true, 1.0);
	g_cvBots = CreateConVar("l4d_scs_botschange", "1", "Change new bots to least prevalent survivor? 1:Enable, 0:Disable", _, true, 0.0, true, 1.0);
	g_cvCookies = CreateConVar("l4d_scs_cookies", "1", "Store player's survivor? 1:Enable, 0:Disable", _, true, 0.0, true, 1.0);
	g_cvZoey = CreateConVar("l4d_scs_zoey", "1", "Prop for Zoey. 0: Rochelle (windows), 1: Zoey (linux), 2: Nick (fakezoey)", _, true, 0.0, true, 2.0);
	g_cvLog = CreateConVar("l4d_scs_log", "1", "Write the gear log (logs/scs_gear_DATE.log)? 1:Enable, 0:Disable", _, true, 0.0, true, 1.0);
	g_cvRefresh = CreateConVar("l4d_scs_refresh", "1", "Refresh weapons after a character change so they sit correctly? 1:Enable, 0:Disable", _, true, 0.0, true, 1.0);
	AutoExecConfig(true, "l4dscs");

	g_smBefore = new StringMap();
	HookEvent("player_spawn", Ev_Spawn);
	HookEvent("player_bot_replace", Ev_PlayerToBot);
	HookEvent("bot_player_replace", Ev_BotToPlayer);
	HookEvent("player_transitioned", Ev_Transitioned);
	HookEvent("player_team", Ev_Team);
	HookEvent("player_death", Ev_Death, EventHookMode_Pre);
	HookEvent("map_transition", Ev_MapTransition, EventHookMode_Pre);
	HookEvent("round_start", Ev_RoundStart, EventHookMode_PostNoCopy);

	for (int i = 1; i <= MaxClients; i++)
		if (IsClientInGame(i)) OnClientPutInServer(i);
	CreateTimer(1.0, Timer_Watch, _, TIMER_REPEAT);

	TopMenu tm;
	if (LibraryExists("adminmenu") && (tm = GetAdminTopMenu()) != null) OnAdminMenuReady(tm);
#if defined SCS_TEST
	RegServerCmd("scs_test", T_Cmd);
#endif
}

void StrLower(char[] s) { for (int i = 0; s[i]; i++) s[i] = CharToLower(s[i]); }

public void OnMapStart()
{
	ConVar cv = FindConVar("precache_all_survivors");
	if (cv != null) cv.IntValue = 1;
	for (int i = 0; i < 8; i++)
		if (!IsModelPrecached(g_sModel[i])) PrecacheModel(g_sModel[i]);

	g_bEnding = false;
	g_bAfterTransition = g_bTransition;
	g_bTransition = false;
	if (!g_bAfterTransition) g_smBefore.Clear();
	g_fMapStart = GetGameTime();
	for (int i = 0; i <= MAXENT; i++) g_iOwner[i] = 0;
	for (int i = 0; i <= MaxClients; i++) { g_iLastPri[i] = 0; g_sWhy[i][0] = '\0'; g_sCtx[i][0] = '\0'; }
	char map[64]; GetCurrentMap(map, sizeof map);
	Log("===== MAP %s %s", map, g_bAfterTransition ? "(next chapter)" : "(new game, vote or manual change)");
}

public void OnMapEnd()
{
	g_bEnding = true;
	g_iRound = 0;		// round_start of the next map fires before OnMapStart
	for (int i = 1; i <= MaxClients; i++) StopApply(i);
}

public void OnClientPutInServer(int client)
{
	g_bTold[client] = false;
	g_iLastPri[client] = 0;
	g_sWhy[client][0] = '\0';
	SDKHook(client, SDKHook_WeaponEquipPost, OnEquip);
	SDKHook(client, SDKHook_WeaponDropPost, OnDrop);
	if (!IsFakeClient(client)) LogGear(client, "entered the game");
	if (!IsFakeClient(client)) QueueCheck(client);
}

public void OnClientDisconnect(int client)
{
	StopApply(client);
	if (IsClientInGame(client) && !g_bEnding) LogGear(client, "disconnecting");
	g_iLastPri[client] = 0;
	g_sCtx[client][0] = '\0';
}

public void OnClientCookiesCached(int client) { if (IsClientInGame(client)) QueueApply(client); }

// ---------------------------------------------------------------- commands and menus

Action CmdCharacter(int client, int args)
{
	char cmd[24]; GetCmdArg(0, cmd, sizeof cmd);
	for (int i = 0; i < 8; i++)
		if (CharToLower(cmd[3]) == CharToLower(g_sName[i][0])) { TryChange(client, client, i, true); break; }
	return Plugin_Handled;
}

Action CmdMenu(int client, int args)
{
	if (client == 0) { ReplyToCommand(client, "[SCS] Character Select Menu is in-game only."); return Plugin_Handled; }
	if (g_cvAdmins.BoolValue && GetUserFlagBits(client) == 0)
	{ ReplyToCommand(client, "[SCS] Character Select Menu is only available to admins."); return Plugin_Handled; }
	char why[64];
	if (!CanChange(client, why, sizeof why)) { ReplyToCommand(client, "[SCS] %s", why); return Plugin_Handled; }
	ShowCharMenu(client, MenuSelf);
	return Plugin_Handled;
}

void ShowCharMenu(int client, MenuHandler handler)
{
	Menu menu = new Menu(handler);
	menu.SetTitle("Choose a character:");
	char id[4];
	for (int i = 0; i < 8; i++) { IntToString(i, id, sizeof id); menu.AddItem(id, g_sName[i]); }
	menu.ExitButton = true;
	menu.Display(client, MENU_TIME_FOREVER);
}

int MenuSelf(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_End) delete menu;
	else if (action == MenuAction_Select) TryChange(client, client, item, true);
	return 0;
}

Action CmdAdminMenu(int client, int args)
{
	if (client == 0) { ReplyToCommand(client, "[SCS] Menu is in-game only."); return Plugin_Handled; }
	Menu menu = new Menu(MenuTarget);
	menu.SetTitle("Select a client:");
	char id[12], name[MAX_NAME_LENGTH];
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsSurvivor(i)) continue;
		IntToString(GetClientUserId(i), id, sizeof id);
		GetClientName(i, name, sizeof name);
		menu.AddItem(id, name);
	}
	menu.ExitButton = true;
	menu.Display(client, MENU_TIME_FOREVER);
	return Plugin_Handled;
}

int MenuTarget(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_End) delete menu;
	else if (action == MenuAction_Cancel && item == MenuCancel_ExitBack && g_hTopMenu != null) g_hTopMenu.Display(client, TopMenuPosition_LastCategory);
	else if (action == MenuAction_Select)
	{
		char id[12]; menu.GetItem(item, id, sizeof id);
		g_iTarget[client] = StringToInt(id);
		ShowCharMenu(client, MenuAdmin);
	}
	return 0;
}

int MenuAdmin(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_End) delete menu;
	else if (action == MenuAction_Select)
	{
		int target = GetClientOfUserId(g_iTarget[client]);
		if (target == 0) PrintToChat(client, "%s That player is no longer here.", TAG);
		else TryChange(client, target, item, false);
	}
	return 0;
}

public void OnAdminMenuReady(Handle topmenu)
{
	TopMenu tm = TopMenu.FromHandle(topmenu);
	if (tm == g_hTopMenu) return;
	g_hTopMenu = tm;
	TopMenuObject cat = tm.FindCategory(ADMINMENU_PLAYERCOMMANDS);
	if (cat != INVALID_TOPMENUOBJECT) tm.AddItem("Select player's survivor", TopItem, cat, "Select player's survivor", ADMFLAG_GENERIC);
}

public void OnLibraryRemoved(const char[] name) { if (StrEqual(name, "adminmenu")) g_hTopMenu = null; }

void TopItem(TopMenu topmenu, TopMenuAction action, TopMenuObject obj, int client, char[] buffer, int maxlen)
{
	if (action == TopMenuAction_DisplayOption) strcopy(buffer, maxlen, "Select player's survivor");
	else if (action == TopMenuAction_SelectOption) CmdAdminMenu(client, 0);
}

Action CmdGear(int client, int args)
{
	LogAll("requested by an admin");
	ReplyToCommand(client, "[SCS] Gear written to the gear log.");
	return Plugin_Handled;
}

// ---------------------------------------------------------------- changing character

bool IsSurvivor(int client) { return client > 0 && client <= MaxClients && IsClientInGame(client) && GetClientTeam(client) == 2; }

void TryChange(int by, int target, int id, bool save)
{
	char why[64];
	if (by == 0) return;
	if (!CanChange(target, why, sizeof why)) { PrintToChat(by, "%s %s", TAG, why); return; }
	Change(target, id, save ? "chosen by player" : "chosen by admin");
	if (save && g_cvCookies.BoolValue && !IsFakeClient(target))
	{
		char s[4]; IntToString(PropFor(id), s, sizeof s);
		g_ckId.Set(target, s);
		g_ckModel.Set(target, g_sModel[id]);
		PrintToChat(target, "%s \x01Your \x05default \x01character is now set to \x03%s\x01.", TAG, g_sName[id]);
	}
}

int PropFor(int id)
{
	if (id != 5) return id;
	switch (g_cvZoey.IntValue) { case 0: return 1; case 2: return 0; }
	return 5;
}

int IdFromModel(const char[] model) { for (int i = 0; i < 8; i++) if (StrEqual(model, g_sModel[i], false)) return i; return -1; }

void Change(int client, int id, const char[] reason)
{
	char now[PLATFORM_MAX_PATH]; GetClientModel(client, now, sizeof now);
	bool sameModel = StrEqual(now, g_sModel[id], false);
	if (sameModel && GetEntProp(client, Prop_Send, "m_survivorCharacter") == PropFor(id)) return;

	int from = IdFromModel(now);
	Log("CHANGE %s -> %s (%s)", Who(client), g_sName[id], reason);
	LogGear(client, "before character change");
	strcopy(g_sCtx[client], sizeof g_sCtx[], "SCS change");
	if (IsFakeClient(client)) SetClientInfo(client, "name", g_sName[id]);
	SetEntProp(client, Prop_Send, "m_survivorCharacter", PropFor(id));
	if (!sameModel) SetEntityModel(client, g_sModel[id]);
	if (!sameModel && g_cvRefresh.BoolValue && IsPlayerAlive(client)) RefreshWeapons(client);
	g_sCtx[client][0] = '\0';
	LogGear(client, from == -1 ? "after character change (from unknown model)" : "after character change");
}

/** False, with a reason, when touching the player's weapons could interrupt or break something. */
bool CanChange(int client, char[] why, int len)
{
	why[0] = '\0';
	if (!IsSurvivor(client)) strcopy(why, len, "Only survivors can change character.");
	else if (!IsPlayerAlive(client)) strcopy(why, len, "You must be alive to change character.");
	else if (GetEntProp(client, Prop_Send, "m_isIncapacitated") || GetEntProp(client, Prop_Send, "m_isHangingFromLedge") || GetEntProp(client, Prop_Send, "m_isFallingFromLedge"))
		strcopy(why, len, "Not while you are down or hanging.");
	else if (L4D_IsPlayerPinned(client)) strcopy(why, len, "Not while an infected has you.");
	else if (L4D_IsPlayerStaggering(client) || IsGettingUp(client)) strcopy(why, len, "Wait until you are back on your feet.");
	else if (GetEntPropEnt(client, Prop_Send, "m_reviveOwner") > 0 || GetEntPropEnt(client, Prop_Send, "m_reviveTarget") > 0 || GetEntProp(client, Prop_Send, "m_iCurrentUseAction") != 0)
		strcopy(why, len, "Finish what you are doing first.");
	else if (GetEntProp(client, Prop_Send, "m_usingMountedGun") || GetEntProp(client, Prop_Send, "m_usingMountedWeapon"))
		strcopy(why, len, "Let go of the mounted gun first.");
	else
	{
		int w = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
		if (w > MaxClients)
		{
			bool known = false;
			for (int s = 0; s < 5; s++) if (GetPlayerWeaponSlot(client, s) == w) known = true;
			if (!known) strcopy(why, len, "Put down what you are carrying first.");
			else if (HasEntProp(w, Prop_Send, "m_bInReload") && GetEntProp(w, Prop_Send, "m_bInReload")) strcopy(why, len, "Finish reloading first.");
			else if (HasEntProp(w, Prop_Send, "m_bPinPulled") && (GetEntProp(w, Prop_Send, "m_bPinPulled") || GetEntPropFloat(w, Prop_Send, "m_fThrowTime") > 0.0)) strcopy(why, len, "Finish throwing first.");
		}
	}
	return why[0] == '\0';
}

bool IsGettingUp(int client) {
	char model[31];
	GetClientModel(client, model, sizeof model);
	switch (model[29]) {
		case 'b': {	//nick
			switch (GetEntProp(client, Prop_Send, "m_nSequence")) {
				case 680, 667, 671, 672, 630, 620, 627:
					return true;
			}
		}

		case 'd': {	//rochelle
			switch (GetEntProp(client, Prop_Send, "m_nSequence")) {
				case 687, 679, 678, 674, 638, 635, 629:
					return true;
			}
		}

		case 'c': {	//coach
			switch (GetEntProp(client, Prop_Send, "m_nSequence")) {
				case 669, 661, 660, 656, 630, 627, 621:
					return true;
			}
		}

		case 'h': {	//ellis
			switch (GetEntProp(client, Prop_Send, "m_nSequence")) {
				case 684, 676, 675, 671, 625, 635, 632:
					return true;
			}
		}

		case 'v': {	//bill
			switch (GetEntProp(client, Prop_Send, "m_nSequence")) {
				case 772, 764, 763, 759, 538, 535, 528:
					return true;
			}
		}

		case 'n': {	//zoey
			switch (GetEntProp(client, Prop_Send, "m_nSequence")) {
				case 824, 823, 819, 809, 547, 544, 537:
					return true;
			}
		}

		case 'e': {	//francis
			switch (GetEntProp(client, Prop_Send, "m_nSequence")) {
				case 775, 767, 766, 762, 541, 539, 531:
					return true;
			}
		}

		case 'a': {	//louis
			switch (GetEntProp(client, Prop_Send, "m_nSequence")) {
				case 772, 764, 763, 759, 538, 535, 528:
					return true;
			}
		}

		case 'w': {	//adawong
			switch (GetEntProp(client, Prop_Send, "m_nSequence")) {
				case 687, 679, 678, 674, 638, 635, 629:
					return true;
			}
		}
	}

	return false;
}

// ---------------------------------------------------------------- remembered character

void StopApply(int client) { delete g_hApply[client]; }

/** (Re)starts the wait. Every restore, takeover or spawn pushes it back, so it runs after the last of them. */
void QueueApply(int client)
{
	if (client < 1 || !IsClientConnected(client) || IsFakeClient(client) || !g_cvCookies.BoolValue || g_bEnding) return;
	delete g_hApply[client];
	g_iTries[client] = 0;
	g_hApply[client] = CreateTimer(0.5, Timer_Apply, client, TIMER_REPEAT);
}

Action Timer_Apply(Handle timer, int client)
{
	if (++g_iTries[client] > APPLY_TRIES) { g_hApply[client] = null; return Plugin_Stop; }
	if (!IsClientInGame(client) || !AreClientCookiesCached(client)) return Plugin_Continue;
	// Idle, dead or not playing yet: the next takeover or spawn starts this again.
	if (GetClientTeam(client) != 2 || !IsPlayerAlive(client)) { g_hApply[client] = null; return Plugin_Stop; }

	char model[PLATFORM_MAX_PATH]; g_ckModel.Get(client, model, sizeof model);
	int id = IdFromModel(model);
	if (id == -1)
	{
		if (!g_bTold[client]) PrintToChat(client, "%s Couldn't load your default character. Type \x05!csm \x01to choose your \x03default \x01character.", TAG);
		g_bTold[client] = true;
		g_hApply[client] = null;
		return Plugin_Stop;
	}
	char why[64];
	if (!CanChange(client, why, sizeof why)) return Plugin_Continue;
	g_hApply[client] = null;
	Change(client, id, "remembered character");
	return Plugin_Stop;
}

// ---------------------------------------------------------------- new bots take the least used character

void Ev_PlayerToBot(Event event, const char[] name, bool nb)
{
	int player = GetClientOfUserId(event.GetInt("player")), bot = GetClientOfUserId(event.GetInt("bot"));
	if (!bot) return;
	LogGear(bot, "bot took a player's place");
	if (player && IsClientInGame(player)) StopApply(player);
	if (player && IsClientInGame(player) && IsFakeClient(player) && GetClientTeam(player) == 2 && g_cvBots.BoolValue)
		RequestFrame(Frame_Bot, GetClientUserId(bot));
}

void Frame_Bot(int userid)
{
	int bot = GetClientOfUserId(userid);
	char why[64];
	if (!bot || !IsSurvivor(bot) || !IsFakeClient(bot) || HumanOf(bot) || !CanChange(bot, why, sizeof why)) return;
	int count[8], best = 0; char model[PLATFORM_MAX_PATH];
	for (int i = 1; i <= MaxClients; i++)
	{
		if (i == bot || !IsSurvivor(i)) continue;
		GetClientModel(i, model, sizeof model);
		int id = IdFromModel(model);
		if (id != -1) count[id]++;
	}
	for (int i = 1; i < 8; i++) if (count[i] < count[best]) best = i;
	Change(bot, best, "new bot, least used character");
}

/** The idle human a bot is standing in for, or 0. */
int HumanOf(int bot) { return HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID") ? GetClientOfUserId(GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID")) : 0; }

// ---------------------------------------------------------------- weapon refresh

void RefreshWeapons(int client)
{
	if (GetEntityCount() > 1950) { Log("Refresh skipped: too many entities on the map (%d).", GetEntityCount()); return; }
	int active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon"), activeSlot = -1, fx[5];
	for (int s = 0; s < 5; s++)
	{
		int w = GetPlayerWeaponSlot(client, s);
		if (w <= MaxClients) continue;
		fx[s] = GetEntProp(w, Prop_Send, "m_fEffects");
		if (w == active) activeSlot = s;
	}
	for (int s = 4; s >= 0; s--) if (s != activeSlot) SwapSlot(client, s);
	if (activeSlot != -1) SwapActive(client, activeSlot);
	// A fresh copy that was never held stays visible. Hide it again if the original was hidden.
	active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	for (int s = 0; s < 5; s++)
	{
		int w = GetPlayerWeaponSlot(client, s);
		if (w > MaxClients && w != active && (fx[s] & 0x20)) SetEntProp(w, Prop_Send, "m_fEffects", GetEntProp(w, Prop_Send, "m_fEffects") | 0x20);
	}
}

void SwapActive(int client, int activeSlot)
{
	SwapSlot(client, activeSlot);
	int w = GetPlayerWeaponSlot(client, activeSlot);
	if (w > MaxClients && GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon") != w)
	{
		char cls[40]; GetEntityClassname(w, cls, sizeof cls);
		FakeClientCommand(client, "use %s", cls);
	}
}

/** Puts a fresh copy in this slot. The original is deleted only after the copy is confirmed in place. */
bool SwapSlot(int client, int slot)
{
	int old = GetPlayerWeaponSlot(client, slot);
	if (old <= MaxClients) return true;
	char cls[40], script[40], model[PLATFORM_MAX_PATH], check[PLATFORM_MAX_PATH];
	GetEntityClassname(old, cls, sizeof cls);
	GetEntPropString(old, Prop_Data, "m_ModelName", model, sizeof model);
	bool melee = StrEqual(cls, "weapon_melee");
	if (melee)
	{
		GetEntPropString(old, Prop_Data, "m_strMapSetScriptName", script, sizeof script);
		if (!script[0] && StrContains(model, "v_tonfa") != -1) script = "tonfa";	// dropped by riot infected without a name
		if (!script[0]) { Log("Refresh: left unidentified melee alone (%s).", model); return true; }
	}

	int type = GetEntProp(old, Prop_Send, "m_iPrimaryAmmoType");
	int reserve = type >= 0 ? GetEntProp(client, Prop_Send, "m_iAmmo", _, type) : 0;
	int clip = GetEntProp(old, Prop_Send, "m_iClip1");
	int skin = GetEntProp(old, Prop_Send, "m_nSkin");
	bool dual = HasEntProp(old, Prop_Send, "m_isDualWielding") && GetEntProp(old, Prop_Send, "m_isDualWielding") != 0;
	bool gun = HasEntProp(old, Prop_Send, "m_upgradeBitVec");
	int upg = gun ? GetEntProp(old, Prop_Send, "m_upgradeBitVec") : 0;
	int upgAmmo = gun ? GetEntProp(old, Prop_Send, "m_nUpgradedPrimaryAmmoLoaded") : 0;

	int fresh = CreateEntityByName(cls);
	if (fresh <= MaxClients) { Log("ALERT refresh: could not create %s, original kept.", cls); return false; }
	if (melee) DispatchKeyValue(fresh, "melee_script_name", script);
	float pos[3]; GetClientAbsOrigin(client, pos); pos[2] += 40.0;
	TeleportEntity(fresh, pos, NULL_VECTOR, NULL_VECTOR);
	bool good = DispatchSpawn(fresh);
	if (good && melee)
	{
		GetEntPropString(fresh, Prop_Data, "m_strMapSetScriptName", check, sizeof check);
		good = StrEqual(check, script, false);
	}
	if (!good) { RemoveEntity(fresh); Log("ALERT refresh: copy of %s was not valid, original kept.", cls); return false; }

	if (!RemovePlayerItem(client, old)) { RemoveEntity(fresh); Log("ALERT refresh: could not take %s off, original kept.", cls); return false; }
	EquipPlayerWeapon(client, fresh);
	if (dual && GetPlayerWeaponSlot(client, slot) == fresh) GivePlayerItem(client, "weapon_pistol");

#if defined SCS_TEST
	if (g_bFail) RemovePlayerItem(client, fresh);
#endif
	bool ok = GetPlayerWeaponSlot(client, slot) == fresh && (!dual || GetEntProp(fresh, Prop_Send, "m_isDualWielding"));
	int keep = ok ? fresh : old;
	if (ok) RemoveEntity(old);
	else
	{
		if (GetPlayerWeaponSlot(client, slot) == fresh) RemovePlayerItem(client, fresh);
		if (IsValidEntity(fresh)) RemoveEntity(fresh);
		EquipPlayerWeapon(client, old);
		Log("ALERT refresh: copy of %s did not arrive, original put back: %s.", cls, GetPlayerWeaponSlot(client, slot) == old ? "yes" : "NO, WEAPON LOST");
	}
	if (GetPlayerWeaponSlot(client, slot) != keep) return false;
	SetEntProp(keep, Prop_Send, "m_iClip1", clip);
	SetEntProp(keep, Prop_Send, "m_nSkin", skin);
	if (gun)
	{
		SetEntProp(keep, Prop_Send, "m_upgradeBitVec", upg);
		SetEntProp(keep, Prop_Send, "m_nUpgradedPrimaryAmmoLoaded", upgAmmo);
	}
	if (type >= 0) SetEntProp(client, Prop_Send, "m_iAmmo", reserve, _, type);
	return ok;
}

// ---------------------------------------------------------------- game events: apply character and log gear

void Ev_Spawn(Event event, const char[] name, bool nb)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (!client || !IsClientInGame(client) || GetClientTeam(client) != 2) return;
	LogGear(client, "spawned");
	QueueApply(client);
}

void Ev_Transitioned(Event event, const char[] name, bool nb)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client && IsClientInGame(client)) LogGear(client, "game says: carried over");
}

void Ev_BotToPlayer(Event event, const char[] name, bool nb)
{
	int client = GetClientOfUserId(event.GetInt("player"));
	if (client) LogGear(client, "took over a bot (event)");
}

void Ev_Team(Event event, const char[] name, bool nb)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client && !IsFakeClient(client) && !g_bEnding && !event.GetBool("disconnect"))
	{
		Log("TEAM %s: %d -> %d", Who(client), event.GetInt("oldteam"), event.GetInt("team"));
		if (event.GetInt("team") != 2) Why(client, "left the survivor team");
	}
}

void Ev_Death(Event event, const char[] name, bool nb)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client && IsSurvivor(client)) { LogGear(client, "died"); Why(client, "died"); }
}

void Ev_RoundStart(Event event, const char[] name, bool nb)
{
	g_iRound++;
	Log("ROUND START #%d on this map%s", g_iRound, g_iRound > 1 ? " (restart)" : "");
	if (g_iRound > 1) for (int i = 1; i <= MaxClients; i++) if (IsClientInGame(i) && !IsFakeClient(i)) QueueCheck(i);
}

void Ev_MapTransition(Event event, const char[] name, bool nb)
{
	if (g_bTransition) return;
	g_bTransition = true;
	g_smBefore.Clear();
	Log("===== CHAPTER END");
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsSurvivor(i)) continue;
		LogGear(i, "chapter end");
		int human = IsFakeClient(i) ? HumanOf(i) : i;
		if (!human) continue;
		char key[12], cls[40]; IntToString(GetClientUserId(human), key, sizeof key);
		int w = IsPlayerAlive(i) ? GetPlayerWeaponSlot(i, 0) : -1;
		cls = "-";
		if (w > MaxClients) GetEntityClassname(w, cls, sizeof cls);
		g_smBefore.SetString(key, cls);
	}
}

public Action L4D2_OnTransitionRestore(int client) { Enter(client, "game restore"); return Plugin_Continue; }
public void L4D2_OnTransitionRestore_Post(int client, Address pkv) { Leave(client, pkv == Address_Null ? "restore finished (no saved data)" : "restore finished"); QueueApply(client); }
public void L4D2_OnTransitionRestore_PostHandled(int client, Address pkv) { Leave(client, "restore blocked by a plugin"); }
public void L4D2_OnRestoreTransitionedSurvivorBots_Post() { LogAll("after the game restored stand-in bots"); }

public Action L4D_OnTakeOverBot(int client)
{
	for (int i = 1; i <= MaxClients; i++)
		if (IsSurvivor(i) && IsFakeClient(i) && client > 0 && HumanOf(i) == client) LogGear(i, "about to be taken over");
	if (client > 0 && client <= MaxClients && !g_sCtx[client][0]) strcopy(g_sCtx[client], sizeof g_sCtx[], "takeover");
	return Plugin_Continue;
}
public void L4D_OnTakeOverBot_Post(int client, bool success) { EndTakeover(client, success ? "takeover done" : "no bot to take over"); if (success) QueueApply(client); }
public void L4D_OnTakeOverBot_PostHandled(int client, bool success) { EndTakeover(client, "takeover blocked by a plugin"); }

void EndTakeover(int client, const char[] what)
{
	if (client < 1 || client > MaxClients) return;
	if (StrEqual(g_sCtx[client], "takeover")) g_sCtx[client][0] = '\0';
	LogGear(client, what);
}

void Enter(int client, const char[] ctx) { if (client < 1 || client > MaxClients) return; LogGear(client, "restore starting"); strcopy(g_sCtx[client], sizeof g_sCtx[], ctx); }
void Leave(int client, const char[] what) { if (client < 1 || client > MaxClients) return; g_sCtx[client][0] = '\0'; LogGear(client, what); }

// ---------------------------------------------------------------- gear log

void OnEquip(int client, int weapon)
{
	if (weapon <= MaxClients || weapon > MAXENT || !IsSurvivor(client)) return;
	g_iOwner[weapon] = GetClientUserId(client);
	if (Detailed() || IsPrimary(client, weapon)) LogWeapon(client, weapon, "got");
}

void OnDrop(int client, int weapon)
{
	if (weapon <= MaxClients || weapon > MAXENT || !IsValidEntity(weapon)) return;
	g_iOwner[weapon] = 0;
	if (EntIndexToEntRef(weapon) == g_iLastPri[client]) Why(client, "dropped");
	if (Detailed() || EntIndexToEntRef(weapon) == g_iLastPri[client]) LogWeapon(client, weapon, "dropped");
}

public void OnEntityDestroyed(int entity)
{
	if (entity <= MaxClients || entity > MAXENT || !g_iOwner[entity]) return;
	int client = GetClientOfUserId(g_iOwner[entity]);
	g_iOwner[entity] = 0;
	if (g_bEnding || g_bTransition || !client || !IsClientInGame(client)) return;
	LogWeapon(client, entity, "DELETED");
	if (EntIndexToEntRef(entity) == g_iLastPri[client])
	{
		char s[64]; Format(s, sizeof s, "deleted during: %s", g_sCtx[client][0] ? g_sCtx[client] : "nothing this plugin tracks");
		Why(client, s);
	}
}

bool Detailed() { return GetGameTime() - g_fMapStart < 120.0; }
bool IsPrimary(int client, int weapon) { return GetPlayerWeaponSlot(client, 0) == weapon; }
void Why(int client, const char[] s) { strcopy(g_sWhy[client], sizeof g_sWhy[], s); g_fWhy[client] = GetGameTime(); }

/** Once a second: did anyone's primary go away, and do we know why? */
Action Timer_Watch(Handle timer)
{
	if (g_bEnding || g_bTransition) return Plugin_Continue;
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsSurvivor(i) || !IsPlayerAlive(i)) { g_iLastPri[i] = 0; continue; }
		int w = GetPlayerWeaponSlot(i, 0);
		if (w > MaxClients)
		{
			g_iLastPri[i] = EntIndexToEntRef(w);
			GetEntityClassname(w, g_sLastPri[i], sizeof g_sLastPri[]);
		}
		else if (g_iLastPri[i])
		{
			char fate[80];
			int e = EntRefToEntIndex(g_iLastPri[i]), owner = 0;
			for (int c = 1; e > MaxClients && c <= MaxClients; c++) if (IsClientInGame(c) && IsPlayerAlive(c) && GetPlayerWeaponSlot(c, 0) == e) owner = c;
			if (e <= MaxClients) fate = "the weapon no longer exists";
			else if (owner) Format(fate, sizeof fate, "now held by %s", Who(owner));
			else fate = "it still exists, on the ground";
			bool recent = g_sWhy[i][0] && GetGameTime() - g_fWhy[i] < 3.0;
			Log("%s %s no longer has a primary (had %s): %s. Last known reason: %s.", e <= MaxClients && !(recent && StrEqual(g_sWhy[i], "dropped")) ? "ALERT" : "NOTE", Who(i), g_sLastPri[i], fate, recent ? g_sWhy[i] : "none");
			LogGear(i, "after losing primary");
			g_iLastPri[i] = 0;
		}
	}
	return Plugin_Continue;
}

/** After a chapter change or restart, compare each player with what they had at the end of the last chapter. */
void QueueCheck(int client)
{
	if (!g_bAfterTransition) return;
	int uid = GetClientUserId(client);
	float t[3] = {2.0, 8.0, 20.0};
	for (int i = 0; i < 3; i++) CreateTimer(t[i], Timer_Check, uid, TIMER_FLAG_NO_MAPCHANGE);
}

Action Timer_Check(Handle timer, int uid)
{
	int client = GetClientOfUserId(uid);
	if (!client || !IsClientInGame(client)) return Plugin_Stop;
	int body = client;
	if (GetClientTeam(client) != 2)
	{
		body = 0;
		for (int i = 1; i <= MaxClients; i++) if (IsSurvivor(i) && IsFakeClient(i) && HumanOf(i) == client) body = i;
	}
	char key[12], had[40]; IntToString(uid, key, sizeof key);
	if (!g_smBefore.GetString(key, had, sizeof had)) { LogGear(client, "check: not here last chapter"); return Plugin_Stop; }
	if (!body) { Log("ALERT %s is not a survivor and has no bot after the chapter change (had %s).", Who(client), had); LogGear(client, "check"); return Plugin_Stop; }
	int w = GetPlayerWeaponSlot(body, 0);
	if (had[0] != '-' && w <= MaxClients)
		Log("ALERT %s LOST PRIMARY over the chapter change: had %s, now none. Last known reason: %s.", Who(client), had, g_sWhy[body][0] ? g_sWhy[body] : "none");
	LogGear(body, "check after chapter change");
	return Plugin_Stop;
}

void Log(const char[] fmt, any ...)
{
	if (!g_cvLog.BoolValue) return;
	char msg[700], day[16], path[PLATFORM_MAX_PATH];
	VFormat(msg, sizeof msg, fmt, 2);
	FormatTime(day, sizeof day, "%Y%m%d");
	BuildPath(Path_SM, path, sizeof path, "logs/scs_gear_%s.log", day);
	LogToFileEx(path, "[%d] %s", GetGameTickCount(), msg);
}

char[] Who(int client)
{
	char s[64];
	if (IsClientConnected(client)) Format(s, sizeof s, "%N(#%d%s)", client, GetClientUserId(client), IsFakeClient(client) ? " bot" : "");
	else Format(s, sizeof s, "slot %d", client);
	return s;
}

void LogWeapon(int client, int weapon, const char[] what)
{
	if (!g_cvLog.BoolValue) return;
	char cls[40]; GetEntityClassname(weapon, cls, sizeof cls);
	Log("  %s %s %s [ent %d]%s%s", Who(client), what, cls, weapon, g_sCtx[client][0] ? " during: " : "", g_sCtx[client]);
}

void LogAll(const char[] what) { for (int i = 1; i <= MaxClients; i++) if (IsSurvivor(i)) LogGear(i, what); }

void LogGear(int client, const char[] what)
{
	if (!g_cvLog.BoolValue || client < 1 || client > MaxClients || !IsClientConnected(client)) return;
	if (!IsClientInGame(client) && !IsValidEntity(client)) { Log("%s | %s | still loading", Who(client), what); return; }
	int team = GetEntProp(client, Prop_Send, "m_iTeamNum");
	if (team != 2) { Log("%s | %s | team %d", Who(client), what, team); return; }
	char gear[400], cls[40], model[PLATFORM_MAX_PATH], extra[48];
	for (int s = 0; s < 5; s++)
	{
		int w = GetPlayerWeaponSlot(client, s);
		if (w <= MaxClients) { Format(gear, sizeof gear, "%s %d:-", gear, s + 1); continue; }
		GetEntityClassname(w, cls, sizeof cls);
		extra[0] = '\0';
		if (s == 0)
		{
			int type = GetEntProp(w, Prop_Send, "m_iPrimaryAmmoType");
			Format(extra, sizeof extra, "(%d/%d up%d)", GetEntProp(w, Prop_Send, "m_iClip1"), type >= 0 ? GetEntProp(client, Prop_Send, "m_iAmmo", _, type) : 0, GetEntProp(w, Prop_Send, "m_upgradeBitVec"));
		}
		else if (s == 1 && StrEqual(cls, "weapon_melee")) { GetEntPropString(w, Prop_Data, "m_strMapSetScriptName", cls, sizeof cls); Format(extra, sizeof extra, "(melee)"); }
		else if (s == 1 && HasEntProp(w, Prop_Send, "m_isDualWielding") && GetEntProp(w, Prop_Send, "m_isDualWielding")) extra = "(dual)";
		ReplaceString(cls, sizeof cls, "weapon_", "");
		Format(gear, sizeof gear, "%s %d:%s%s#%d", gear, s + 1, cls, extra, w);
	}
	GetEntPropString(client, Prop_Data, "m_ModelName", model, sizeof model);
	int id = IdFromModel(model), human = IsFakeClient(client) ? HumanOf(client) : 0;
	Log("%s | %s | %s%s hp%d %s%s%s |%s", Who(client), what, IsPlayerAlive(client) ? "alive" : "DEAD", GetEntProp(client, Prop_Send, "m_isIncapacitated") ? " DOWN" : "",
		GetEntProp(client, Prop_Send, "m_iHealth"), id == -1 ? "?" : g_sName[id], human ? " for " : "", human ? Who(human) : "", gear);
}

#if defined SCS_TEST
#include "scs_test.inc"
#endif
