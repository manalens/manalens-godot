package dev.manalens.godot;

import android.app.Activity;
import android.content.Context;

import com.android.installreferrer.api.InstallReferrerClient;
import com.android.installreferrer.api.InstallReferrerStateListener;
import com.android.installreferrer.api.ReferrerDetails;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import java.util.HashSet;
import java.util.Set;

/**
 * The Manalens Android plugin (Godot 4.2+ "v2" plugin, P-3032): reads the
 * Google Play Install Referrer for the Manalens SDK
 * (addons/manalens/manalens.gd). The SDK calls getInstallReferrer() once and
 * gets one install_referrer signal: (code, referrer, click seconds, install
 * begin seconds). code is an InstallReferrerResponse code: 0 OK,
 * 1 SERVICE_UNAVAILABLE, 2 FEATURE_NOT_SUPPORTED, 3 DEVELOPER_ERROR,
 * -1 SERVICE_DISCONNECTED. The seconds are decimal text ("0" when Play gives
 * none), so the values reach GDScript as they are. No advertising ID, no
 * runtime permission, no prompt.
 */
public class ManalensInstallReferrer extends GodotPlugin {
    static final String SIGNAL = "install_referrer";
    static final int OK = InstallReferrerClient.InstallReferrerResponse.OK;
    static final int SERVICE_UNAVAILABLE = InstallReferrerClient.InstallReferrerResponse.SERVICE_UNAVAILABLE;
    static final int SERVICE_DISCONNECTED = InstallReferrerClient.InstallReferrerResponse.SERVICE_DISCONNECTED;

    private boolean asking = false;

    public ManalensInstallReferrer(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "ManalensInstallReferrer";
    }

    @Override
    public Set<SignalInfo> getPluginSignals() {
        Set<SignalInfo> signals = new HashSet<>();
        signals.add(new SignalInfo(SIGNAL, Integer.class, String.class, String.class, String.class));
        return signals;
    }

    /** Ask Play for the install referrer. The answer is the install_referrer signal. */
    @UsedByGodot
    public void getInstallReferrer() {
        final Activity activity = getActivity();
        if (activity == null) {
            answer(SERVICE_UNAVAILABLE, "", 0L, 0L);
            return;
        }
        synchronized (this) {
            if (asking) {
                return;
            }
            asking = true;
        }
        activity.runOnUiThread(new Runnable() {
            @Override
            public void run() {
                connect(activity.getApplicationContext());
            }
        });
    }

    private void connect(Context context) {
        final InstallReferrerClient client;
        try {
            client = InstallReferrerClient.newBuilder(context).build();
        } catch (RuntimeException e) {
            finish(null, SERVICE_UNAVAILABLE, "", 0L, 0L);
            return;
        }
        final boolean[] done = {false};
        try {
            client.startConnection(new InstallReferrerStateListener() {
                @Override
                public void onInstallReferrerSetupFinished(int code) {
                    if (done[0]) {
                        return;
                    }
                    done[0] = true;
                    if (code != OK) {
                        finish(client, code, "", 0L, 0L);
                        return;
                    }
                    try {
                        ReferrerDetails details = client.getInstallReferrer();
                        String referrer = details.getInstallReferrer();
                        finish(client, OK, referrer == null ? "" : referrer,
                                details.getReferrerClickTimestampSeconds(),
                                details.getInstallBeginTimestampSeconds());
                    } catch (Exception e) {
                        // RemoteException or a lost connection: try again on the next launch.
                        finish(client, SERVICE_UNAVAILABLE, "", 0L, 0L);
                    }
                }

                @Override
                public void onInstallReferrerServiceDisconnected() {
                    if (done[0]) {
                        return;
                    }
                    done[0] = true;
                    finish(client, SERVICE_DISCONNECTED, "", 0L, 0L);
                }
            });
        } catch (RuntimeException e) {
            // For example a SecurityException on a device without the Play Store service.
            if (!done[0]) {
                done[0] = true;
                finish(client, SERVICE_UNAVAILABLE, "", 0L, 0L);
            }
        }
    }

    private void finish(InstallReferrerClient client, int code, String referrer, long clickSeconds, long installBeginSeconds) {
        if (client != null) {
            try {
                client.endConnection();
            } catch (RuntimeException ignored) {
                // Already closed.
            }
        }
        synchronized (this) {
            asking = false;
        }
        answer(code, referrer, clickSeconds, installBeginSeconds);
    }

    /** Emit the signal on the Godot thread: GDScript runs there. */
    private void answer(final int code, final String referrer, final long clickSeconds, final long installBeginSeconds) {
        runOnRenderThread(new Runnable() {
            @Override
            public void run() {
                emitSignal(SIGNAL, Integer.valueOf(code), referrer, Long.toString(clickSeconds), Long.toString(installBeginSeconds));
            }
        });
    }
}
