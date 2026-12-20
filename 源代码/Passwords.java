import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.HexFormat;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

final class Passwords {
    static final int ITERATIONS = 210_000;
    private static final SecureRandom RANDOM = new SecureRandom();
    private static final HexFormat HEX = HexFormat.of();

    record Credential(String salt, String hash) {}

    static String randomHex(int bytes) {
        byte[] value = new byte[bytes];
        RANDOM.nextBytes(value);
        return HEX.formatHex(value);
    }

    static String hash(char[] password, String salt) throws GeneralSecurityException {
        PBEKeySpec spec = new PBEKeySpec(password, HEX.parseHex(salt), ITERATIONS, 256);
        try {
            return HEX.formatHex(SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
                    .generateSecret(spec).getEncoded());
        } finally {
            spec.clearPassword();
        }
    }

    static Credential create(char[] password) throws GeneralSecurityException {
        if (password.length < 8 || password.length > 128) {
            throw new IllegalArgumentException("密码长度须为 8 到 128 个字符");
        }
        String salt = randomHex(16);
        return new Credential(salt, hash(password, salt));
    }
}
