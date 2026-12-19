# Discord-FollowUser-Plugin

BetterDiscord plugin by **btc** that automatically follows a selected user into voice channels.

## Features
- Right-click a user -> **Follow User** / **Unfollow User**
- Automatically joins the followed user's current voice channel
- Updates when the followed user moves voice channels
- Simple settings panel (shows followed user ID + stop button)
- Keeps the existing local plugin data key (FollowUser / ollowUserId)

## Install
1. Put FollowUser.plugin.js in %APPDATA%\BetterDiscord\plugins
2. Restart Discord (Ctrl+R)
3. Enable **FollowUser** in BetterDiscord

Or run inject.cmd (Windows) to copy plugins from this folder into BetterDiscord.

## Notes
- The plugin only follows when the target user is in a voice channel.
- It does not auto-disconnect you if the followed user leaves voice.