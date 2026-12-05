/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import org.telegram.ui.LaunchActivity;

/**
 * Telegram opened by the «T» button of our messenger (Cloud Messenger / Vice Me; TALK-IN-ME.md): the same screens as
 * LaunchActivity, but launchMode singleTop and no task affinity of its own, so Android puts it into the messenger's task
 * (the messenger starts it without FLAG_ACTIVITY_NEW_TASK) — one card in Recents, back from its root goes to the
 * messenger's chats. Since Android 12 the task affinity carries the app's uid, so LaunchActivity (singleTask) can never
 * join the messenger's task; LaunchActivity itself stays as in Telegram (singleTask) for our own icon, notifications and
 * «share». One Telegram screen at a time: MeLink.created closes the other one when this one starts and back.
 */
public class MeLaunchActivity extends LaunchActivity {
}
