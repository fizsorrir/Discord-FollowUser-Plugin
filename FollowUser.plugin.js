/**
 * @name FollowUser
 * @author btc
 * @version 1.0.2
 * @description Automatically follows a selected user into voice channels.
 * @source https://github.com/fizsorrir/Discord-FollowUser-Plugin
 */

module.exports = class FollowUser {
    constructor() {
        this.followUserId = BdApi.Data.load("FollowUser", "followUserId") ?? "";
        this._lastChanId = undefined; // undefined = not initialized yet
        this._interval = null;
        this._patch = null;
        this._dispatcher = null;
        this._onVoiceState = null;
        this._selectVoiceChannel = null;
        this._stores = {};
    }

    start() {
        try { this._resolveStores(); } catch (e) { console.error("[FollowUser] resolveStores error", e); }

        // Patch menu first so the option always appears even if something else fails.
        try { this._patchContextMenu(); } catch (e) { console.error("[FollowUser] context menu patch setup error", e); }

        try { this._resolveActions(); } catch (e) { console.error("[FollowUser] resolveActions error", e); }
        try { this._subscribe(); } catch (e) { console.error("[FollowUser] subscribe error", e); }

        try {
            // Slow fallback poll (voice state events handle most cases)
            this._interval = setInterval(() => this._tick(false), 2000);

            // If a followed user is already saved, sync immediately
            if (this.followUserId) {
                this._lastChanId = undefined;
                this._tick(true);
            }
        } catch (err) {
            console.error("[FollowUser] start error", err);
            BdApi.UI.showToast("FollowUser: failed to start (check console).", { type: "error" });
        }
    }

    stop() {
        try { this._patch?.(); } catch {}
        this._patch = null;

        try {
            if (this._interval) clearInterval(this._interval);
        } catch {}
        this._interval = null;

        try {
            if (this._dispatcher && this._onVoiceState) {
                this._dispatcher.unsubscribe?.("VOICE_STATE_UPDATES", this._onVoiceState);
                this._dispatcher.unsubscribe?.("VOICE_STATE_UPDATE", this._onVoiceState);
            }
        } catch {}

        this._dispatcher = null;
        this._onVoiceState = null;
        this._selectVoiceChannel = null;
        this._stores = {};
        this._lastChanId = undefined;
    }

    _resolveStores() {
        const W = BdApi.Webpack;
        this._stores = {
            VoiceStateStore: W.getStore?.("VoiceStateStore"),
            SelectedChannelStore: W.getStore?.("SelectedChannelStore"),
            UserStore: W.getStore?.("UserStore"),
            GuildStore: W.getStore?.("GuildStore"),
            ChannelStore: W.getStore?.("ChannelStore")
        };
    }

    _resolveActions() {
        const W = BdApi.Webpack;

        // Try common locations for selectVoiceChannel
        const candidates = [
            W.getByKeys?.("selectVoiceChannel", "selectChannel"),
            W.getByKeys?.("selectVoiceChannel"),
            W.getByKeys?.("disconnect", "selectVoiceChannel")
        ].filter(Boolean);

        for (const mod of candidates) {
            if (typeof mod?.selectVoiceChannel === "function") {
                this._selectVoiceChannel = mod.selectVoiceChannel.bind(mod);
                return;
            }
        }

        const byExport = W.getModule?.(m => typeof m?.selectVoiceChannel === "function", { searchExports: true });
        if (typeof byExport?.selectVoiceChannel === "function") {
            this._selectVoiceChannel = byExport.selectVoiceChannel.bind(byExport);
            return;
        }

        const byString = W.getByStrings?.("selectVoiceChannel", "selectChannel", { searchExports: true });
        if (typeof byString?.selectVoiceChannel === "function") {
            this._selectVoiceChannel = byString.selectVoiceChannel.bind(byString);
        } else if (typeof byString === "function") {
            this._selectVoiceChannel = byString;
        }
    }

    _patchContextMenu() {
        // Proven working pattern for this Discord/BD setup
        const unpatch = BdApi.ContextMenu.patch("user-context", (tree, { user }) => {
            try {
                if (!user) return;
                const me = BdApi.Webpack.getStore("UserStore")?.getCurrentUser?.();
                if (me?.id && user.id === me.id) return;
                if (JSON.stringify(tree).includes("fu-follow-user")) return;

                const children = tree?.props?.children;
                if (!Array.isArray(children)) return;

                const followed = this.followUserId === user.id;
                children.splice(-1, 0,
                    BdApi.ContextMenu.buildItem({ type: "separator" }),
                    BdApi.ContextMenu.buildItem({
                        type: "text",
                        id: "fu-follow-user",
                        label: followed ? "Unfollow User" : "Follow User",
                        action: () => this._setFollow(followed ? "" : user.id, user)
                    })
                );
            } catch (err) {
                console.error("[FollowUser] context menu patch error", err);
            }
        });

        this._patch = typeof unpatch === "function" ? unpatch : null;
    }

    _subscribe() {
        try {
            this._dispatcher = BdApi.Webpack.getByKeys?.("dispatch", "subscribe", "register") ||
                               BdApi.Webpack.getModule?.(m => m?.dispatch && m?.subscribe && m?.register, { searchExports: true }) ||
                               null;
        } catch {
            this._dispatcher = null;
        }

        if (this._dispatcher?.subscribe) {
            this._onVoiceState = (payload) => {
                try {
                    if (!this.followUserId) return;

                    // Fast path: only react when relevant, but tolerate unknown payload shapes
                    const updates = payload?.voiceStates || payload?.updates || payload?.voice_states;
                    if (Array.isArray(updates)) {
                        const relevant = updates.some(v => (v?.userId || v?.user_id) === this.followUserId);
                        if (!relevant) return;
                    }

                    this._tick(false);
                } catch {}
            };

            try { this._dispatcher.subscribe("VOICE_STATE_UPDATES", this._onVoiceState); } catch {}
            try { this._dispatcher.subscribe("VOICE_STATE_UPDATE", this._onVoiceState); } catch {}
        }
    }

    _setFollow(userId, user) {
        const nextId = userId || "";
        const same = this.followUserId && nextId && this.followUserId === nextId;

        // Toggle if called again for same user
        this.followUserId = same ? "" : nextId;
        BdApi.Data.save("FollowUser", "followUserId", this.followUserId);
        this._lastChanId = undefined;

        if (!this.followUserId) {
            BdApi.UI.showToast("FollowUser: stopped following.", { type: "info" });
            return;
        }

        const name = user?.globalName || user?.username || "user";
        BdApi.UI.showToast(`FollowUser: now following ${name}.`, { type: "success" });

        // Join immediately if the target is already in a voice channel
        this._tick(true);
    }

    _getCurrentUserId() {
        return this._stores.UserStore?.getCurrentUser?.()?.id || null;
    }

    _getMyVoiceChannelId() {
        try {
            const selected = this._stores.SelectedChannelStore?.getVoiceChannelId?.();
            if (selected) return selected;
        } catch {}

        // Fallback: look up my own voice state
        try {
            const me = this._getCurrentUserId();
            if (!me) return null;
            return this._findUserVoiceChannelId(me);
        } catch {}

        return null;
    }

    _findUserVoiceChannelId(userId) {
        if (!userId) return null;
        const VSS = this._stores.VoiceStateStore;
        const GS = this._stores.GuildStore;
        if (!VSS) return null;

        // 1) Search by guild (most reliable)
        try {
            const guilds = GS?.getGuilds?.() || {};
            for (const guildId of Object.keys(guilds)) {
                const state = VSS.getVoiceStateForUser?.(userId, guildId);
                if (state?.channelId) return state.channelId;
            }
        } catch {}

        // 2) All voice states map
        try {
            const all = VSS.getAllVoiceStates?.() || {};
            for (const guildStates of Object.values(all)) {
                const entry = guildStates?.[userId];
                if (entry?.channelId) return entry.channelId;
            }
        } catch {}

        // 3) Direct/null-guild lookup (DM/group calls / some client variants)
        try {
            const direct = VSS.getVoiceStateForUser?.(userId);
            if (direct?.channelId) return direct.channelId;
        } catch {}
        try {
            const directNull = VSS.getVoiceStateForUser?.(userId, null);
            if (directNull?.channelId) return directNull.channelId;
        } catch {}

        // 4) Fallback scan by known channels
        try {
            const ChannelStore = this._stores.ChannelStore;
            const guilds = GS?.getGuilds?.() || {};
            for (const guildId of Object.keys(guilds)) {
                const chans = ChannelStore?.getMutableGuildChannelsForGuild?.(guildId) || {};
                for (const chanId of Object.keys(chans)) {
                    const states = VSS.getVoiceStatesForChannel?.(chanId);
                    const list = Array.isArray(states) ? states : (states ? Object.values(states) : []);
                    if (list.some(s => (s?.userId || s?.user_id) === userId && (s?.channelId || s?.channel_id))) {
                        return chanId;
                    }
                }
            }
        } catch {}

        return null;
    }

    _resolveSelectVoiceChannel() {
        if (typeof this._selectVoiceChannel === "function") return this._selectVoiceChannel;
        this._resolveActions();
        return typeof this._selectVoiceChannel === "function" ? this._selectVoiceChannel : null;
    }

    _joinVoiceChannel(channelId) {
        const fn = this._resolveSelectVoiceChannel();
        if (typeof fn !== "function") {
            BdApi.UI.showToast("FollowUser: could not find the voice channel join function.", { type: "error" });
            return false;
        }

        try {
            fn(channelId);
            return true;
        } catch (err) {
            console.error("[FollowUser] failed to select voice channel", err);
            BdApi.UI.showToast("FollowUser: failed to join the voice channel.", { type: "error" });
            return false;
        }
    }

    _tick(force = false) {
        try {
            if (!this.followUserId) return;

            // Re-resolve stores/actions if Discord reloaded modules
            if (!this._stores.VoiceStateStore || !this._stores.SelectedChannelStore) this._resolveStores();

            const targetChanId = this._findUserVoiceChannelId(this.followUserId);

            // First sync: capture baseline, but if forced (new follow/start) we can join immediately.
            if (this._lastChanId === undefined) {
                this._lastChanId = targetChanId ?? null;
                if (!force) return;
            }

            if (targetChanId === this._lastChanId && !force) return;

            const previous = this._lastChanId;
            this._lastChanId = targetChanId ?? null;

            // If target left voice, just track state (no auto-disconnect)
            if (!targetChanId) return;

            // Avoid unnecessary switch if already in the same VC
            const myChanId = this._getMyVoiceChannelId();
            if (myChanId && myChanId === targetChanId) return;

            const ok = this._joinVoiceChannel(targetChanId);
            if (ok && previous !== targetChanId) {
                BdApi.UI.showToast("FollowUser: joined the followed user's voice channel.", { type: "success" });
            }
        } catch (err) {
            console.error("[FollowUser] tick error", err);
        }
    }

    getSettingsPanel() {
        const wrap = document.createElement("div");
        wrap.style.padding = "10px";
        wrap.style.color = "var(--text-normal)";
        wrap.style.fontFamily = "var(--font-primary)";

        const title = document.createElement("div");
        title.style.fontWeight = "600";
        title.style.marginBottom = "8px";
        title.textContent = "FollowUser (btc)";

        const status = document.createElement("div");
        status.style.marginBottom = "10px";
        status.style.opacity = "0.9";
        status.textContent = this.followUserId
            ? `Following ID: ${this.followUserId}`
            : "No user is being followed.";

        const btn = document.createElement("button");
        btn.textContent = "Stop following";
        btn.style.padding = "8px 12px";
        btn.style.borderRadius = "8px";
        btn.style.border = "1px solid var(--background-modifier-accent)";
        btn.style.background = "var(--button-secondary-background)";
        btn.style.color = "var(--text-normal)";
        btn.style.cursor = "pointer";
        btn.onclick = () => {
            this._setFollow("", null);
            status.textContent = "No user is being followed.";
        };

        const hint = document.createElement("div");
        hint.style.marginTop = "10px";
        hint.style.fontSize = "12px";
        hint.style.opacity = "0.8";
        hint.textContent = "Right-click a user and use the context menu to follow/unfollow them.";

        wrap.append(title, status, btn, hint);
        return wrap;
    }
};
