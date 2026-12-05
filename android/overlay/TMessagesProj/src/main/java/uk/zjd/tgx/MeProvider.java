/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 */
package uk.zjd.tgx;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;

/**
 * content://uk.zjd.cloudtalk.me/unread — the number of unread chats (the launcher badge number) for our messenger only
 * (its «T» button; TALK-IN-ME.md): the caller must be uk.zjd.cloudmessenger signed with its release key (OurApps).
 * Read only, one row, column «count». Nobody else gets anything.
 */
public final class MeProvider extends ContentProvider {
    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection, String[] selectionArgs, String sortOrder) {
        final String caller = getCallingPackage();
        if (getContext() == null || !MeLink.ME.equals(caller) || !OurApps.verify(getContext(), caller) || !"/unread".equals(uri.getPath())) {
            return null;
        }
        final MatrixCursor c = new MatrixCursor(new String[]{"count"});
        c.addRow(new Object[]{MeLink.unreadNow(getContext())});
        return c;
    }

    @Override
    public String getType(Uri uri) {
        return null;
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        return null;
    }

    @Override
    public int delete(Uri uri, String selection, String[] selectionArgs) {
        return 0;
    }

    @Override
    public int update(Uri uri, ContentValues values, String selection, String[] selectionArgs) {
        return 0;
    }
}
