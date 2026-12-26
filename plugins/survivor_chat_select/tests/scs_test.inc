native int CreateSurvivorBot();
int tB, tI, tS, tPass, tBad, tEnt; char tA[1200];
char TP[8][] = {"weapon_rifle_ak47","weapon_rifle_m60","weapon_pumpshotgun","weapon_sniper_awp","weapon_grenade_launcher","weapon_smg","weapon_autoshotgun","weapon_hunting_rifle"};
char TS[8][] = {"dual","machete","weapon_pistol_magnum","weapon_chainsaw","fireaxe","weapon_pistol","tonfa","katana"};
char TG[3][] = {"weapon_molotov","weapon_pipe_bomb","weapon_vomitjar"};
char TK[4][] = {"weapon_first_aid_kit","weapon_defibrillator","weapon_upgradepack_incendiary","weapon_upgradepack_explosive"};
char TD[2][] = {"weapon_pain_pills","weapon_adrenaline"};
Action T_Cmd(int a){ char s[16]; GetCmdArg(1,s,sizeof s);
 if(StrEqual(s,"bot")){ tB=CreateSurvivorBot(); PrintToServer("TEST bot=%d",tB); SetEntityMoveType(tB,MOVETYPE_NONE); SetEntProp(tB,Prop_Data,"m_takedamage",0);} 
 else if(StrEqual(s,"run")){ tI=0;tS=0;tEnt=GetEntityCount(); CreateTimer(0.12,T_Step,_,TIMER_REPEAT);} 
 else if(StrEqual(s,"die")) ForcePlayerSuicide(tB);
 else if(StrEqual(s,"states")) T_States();
 else if(StrEqual(s,"lose")) { T_Give(0); CreateTimer(1.6,T_Lose,0); CreateTimer(3.4,T_Lose,1); CreateTimer(5.2,T_Lose,2); }
 else if(StrEqual(s,"end")) { T_Give(0); char u[12];IntToString(GetClientUserId(tB),u,sizeof u); Event e=CreateEvent("map_transition",true); e.Fire(); PrintToServer("TEST transition flag=%d",g_bTransition); g_smBefore.SetString(u,"weapon_rifle_ak47"); ServerCommand("changelevel c1m2_streets"); }
 else if(StrEqual(s,"after")) PrintToServer("TEST after=%d kept=%d",g_bAfterTransition,g_smBefore.Size);
 return Plugin_Handled; }
void T_Ok(bool ok,const char[] n){ if(ok)tPass++; else tBad++; PrintToServer("TEST %s %s",ok?"pass":"FAIL",n); }
void T_Wipe(){ for(int s=0;s<5;s++){int w; while((w=GetPlayerWeaponSlot(tB,s))>0){RemovePlayerItem(tB,w);RemoveEntity(w);}} }
void T_Give(int n){ T_Wipe(); GivePlayerItem(tB,TP[n]); if(StrEqual(TS[n],"dual")){GivePlayerItem(tB,"weapon_pistol");GivePlayerItem(tB,"weapon_pistol");} else GivePlayerItem(tB,TS[n]);
 GivePlayerItem(tB,TG[n%3]);GivePlayerItem(tB,TK[n%4]);GivePlayerItem(tB,TD[n%2]);
 int w=GetPlayerWeaponSlot(tB,0); SetEntProp(w,Prop_Send,"m_iClip1",n==1?0:3+n);SetEntProp(w,Prop_Send,"m_upgradeBitVec",n%2?4:5);SetEntProp(w,Prop_Send,"m_nUpgradedPrimaryAmmoLoaded",n%2?0:2);SetEntProp(w,Prop_Send,"m_nSkin",n%2);
 int t=GetEntProp(w,Prop_Send,"m_iPrimaryAmmoType"); if(t>=0)SetEntProp(tB,Prop_Send,"m_iAmmo",31+n,_,t); w=GetPlayerWeaponSlot(tB,1); if(w>0&&!StrEqual(TS[n],"machete"))SetEntProp(w,Prop_Send,"m_iClip1",9);
 char c[40]; int sl=n%2; w=GetPlayerWeaponSlot(tB,sl); if(w>0){GetEntityClassname(w,c,sizeof c);FakeClientCommand(tB,"use %s",c);} }
void T_Snap(char[] o,int len){ o[0]='\0'; int act=GetEntPropEnt(tB,Prop_Send,"m_hActiveWeapon"); for(int s=0;s<5;s++){int w=GetPlayerWeaponSlot(tB,s); if(w<=0){Format(o,len,"%s [none]",o);continue;} char c[40],q[40]; GetEntityClassname(w,c,sizeof c); if(StrEqual(c,"weapon_melee"))GetEntPropString(w,Prop_Data,"m_strMapSetScriptName",q,sizeof q);
 int t=GetEntProp(w,Prop_Send,"m_iPrimaryAmmoType"); char m[96]; GetEntPropString(w,Prop_Data,"m_ModelName",m,sizeof m);
 Format(o,len,"%s [%s%s c%d r%d u%d/%d d%d k%d act%d fx%d st%d wm%d par%d %s]",o,c,q,GetEntProp(w,Prop_Send,"m_iClip1"),t>=0?GetEntProp(tB,Prop_Send,"m_iAmmo",_,t):-1,s==0?GetEntProp(w,Prop_Send,"m_upgradeBitVec"):0,s==0?GetEntProp(w,Prop_Send,"m_nUpgradedPrimaryAmmoLoaded"):0,HasEntProp(w,Prop_Send,"m_isDualWielding")?GetEntProp(w,Prop_Send,"m_isDualWielding"):0,GetEntProp(w,Prop_Send,"m_nSkin"),w==act,GetEntProp(w,Prop_Send,"m_fEffects"),GetEntProp(w,Prop_Send,"m_iState"),GetEntProp(w,Prop_Send,"m_iWorldModelIndex"),GetEntPropEnt(w,Prop_Data,"m_hMoveParent")==tB,m[strlen(m)>24?strlen(m)-24:0]);} }
Action T_Step(Handle h){ char b[1200],n[64];
 switch(tS++){ case 0:T_Give(tI%8); case 2:{ T_Snap(tA,sizeof tA); int r[5]; for(int s=0;s<5;s++)r[s]=EntIndexToEntRef(GetPlayerWeaponSlot(tB,s)); g_bFail=tI>=16; char w[64]; if(!CanChange(tB,w,sizeof w))PrintToServer("TEST note blocked: %s",w); int to=(tI*3+4+tI/8)%8; char mm[96];GetClientModel(tB,mm,sizeof mm); if(IdFromModel(mm)==to)to=(to+4)%8; Change(tB,to,"test"); g_bFail=false; int same=0; for(int s=0;s<5;s++)if(EntIndexToEntRef(GetPlayerWeaponSlot(tB,s))==r[s])same++; PrintToServer("TEST set%d same-entities=%d",tI,same);} 
 case 5:{ T_Snap(b,sizeof b); Format(n,sizeof n,"%s set %d",tI>=16?"forced failure keeps originals":"swap",tI); if(tI>=16){ReplaceString(b,sizeof b,"wm273","wm236");} bool ok=StrEqual(tA,b); T_Ok(ok,n); if(!ok){PrintToServer(" before%s",tA);PrintToServer(" after %s",b);} tS=0; if(++tI>=20){ T_Wipe(); PrintToServer("TEST ents %d -> %d pass=%d fail=%d",tEnt,GetEntityCount(),tPass,tBad); return Plugin_Stop;} } }
 return Plugin_Continue; }
void T_States(){ char w[64]; T_Give(0); T_Ok(CanChange(tB,w,sizeof w),"normal allowed"); if(w[0])PrintToServer(" %s",w);
 char p[6][]={"m_isIncapacitated","m_isHangingFromLedge","m_usingMountedGun","m_iCurrentUseAction","m_usingMountedWeapon","m_isFallingFromLedge"}; for(int i=0;i<6;i++){int o=GetEntProp(tB,Prop_Send,p[i]);SetEntProp(tB,Prop_Send,p[i],1);bool c=CanChange(tB,w,sizeof w);SetEntProp(tB,Prop_Send,p[i],o);T_Ok(!c,p[i]);}
 char e[4][]={"m_pounceAttacker","m_tongueOwner","m_jockeyAttacker","m_reviveOwner"}; for(int i=0;i<4;i++){SetEntPropEnt(tB,Prop_Send,e[i],tB);bool c=CanChange(tB,w,sizeof w);SetEntPropEnt(tB,Prop_Send,e[i],-1);T_Ok(!c,e[i]);}
 int a=GetEntPropEnt(tB,Prop_Send,"m_hActiveWeapon"); if(a>0&&HasEntProp(a,Prop_Send,"m_bInReload")){SetEntProp(a,Prop_Send,"m_bInReload",1);bool c=CanChange(tB,w,sizeof w);SetEntProp(a,Prop_Send,"m_bInReload",0);T_Ok(!c,"reloading");} 
 T_Ok(CanChange(tB,w,sizeof w),"allowed again"); Frame_Bot(GetClientUserId(tB)); }
Action T_Lose(Handle h,int k){ int w=GetPlayerWeaponSlot(tB,0); if(k==0&&w>0)RemoveEntity(w); else if(k==1){GivePlayerItem(tB,"weapon_smg");CreateTimer(1.2,T_Lose,3);} else if(k==3&&w>0)SDKHooks_DropWeapon(tB,w,_,_,g_bAfterTransition);
 else if(k==2){ g_bAfterTransition=true; char u[12];IntToString(GetClientUserId(tB),u,sizeof u); g_smBefore.SetString(u,"weapon_rifle_ak47"); Timer_Check(null,GetClientUserId(tB)); } return Plugin_Stop; }
