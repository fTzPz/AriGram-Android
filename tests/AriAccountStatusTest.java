package org.telegram.ui;

public final class AriAccountStatusTest {
    private static String status(Object id, Object role, Object plan, Object premium, Object end, Object open) {
        return AriAccountStatus.describe(246, 100, id, end, role, plan, premium, open, true);
    }
    private static void reject(Object id, Object role, Object plan, Object premium, Object end, Object open) {
        try {
            status(id, role, plan, premium, end, open);
            throw new AssertionError("Invalid response accepted");
        } catch (IllegalArgumentException expected) { }
    }
    public static void main(String[] args) {
        String founder = status(246L, "FOUNDER", "LIFETIME_PREMIUM", null, 200, 1);
        if (!founder.contains("бессрочно") || !founder.contains("Привязка действует до")) throw new AssertionError();
        if (!status(246, "USER", "PREMIUM", 500L, 200, 0).contains("Premium до")) throw new AssertionError();
        if (!status(246, "USER", "FREE", 100, 200, 2).contains("Бесплатный")) throw new AssertionError();
        reject(247, "USER", "FREE", null, 200, 2);
        reject("246", "USER", "FREE", null, 200, 2);
        reject(246, "USER", "PREMIUM", 100, 200, 2);
        reject(246, "USER", "LIFETIME_PREMIUM", null, 200, 2);
        reject(246, "FOUNDER", "FREE", null, 200, 2);
        reject(246, "FOUNDER", "LIFETIME_PREMIUM", 200, 200, 2);
        reject(246, "USER", "FREE", null, 100, 2);
        reject(246, "USER", "FREE", null, 200, -1);
        reject(246, "USER", "FREE", null, 200.5, 0);
        if (AriAccountStatus.retrySeconds("225") != 225 || AriAccountStatus.retrySeconds("-1") != 0
                || AriAccountStatus.retrySeconds("999999999") != 0 || AriAccountStatus.retrySeconds(null) != 0)
            throw new AssertionError();
        System.out.println("AriGram account, expiry and retry checks passed");
    }
}
