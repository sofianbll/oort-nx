package io.github.sofianbll.oortnx.cloud;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Collection;
import java.util.UUID;

/** Publishes a new shared file, or accepts an already verified publication. It never removes a document. */
final class CloudFilePlacement {
    interface Folder<Document> {
        Document findFile(String name) throws IOException;
        Document createFile(String name) throws IOException;
        InputStream read(Document document) throws IOException;
        OutputStream write(Document document) throws IOException;
        Document rename(Document document, String name) throws IOException;
    }

    interface Source {
        InputStream open() throws IOException;
    }

    static final class MissingSource extends IOException {}
    static final class InvalidCopy extends IOException {}

    private CloudFilePlacement() {}

    static <Document> boolean alreadyPlaced(Folder<Document> folder, String name, long size, String sha256)
            throws IOException {
        Document existing = folder.findFile(name);
        if (existing == null) return false;
        if (!matches(folder.read(existing), size, sha256)) throw new IOException("Destination differs");
        return true;
    }

    static void verifySource(Source source, long size, String sha256) throws IOException {
        InputStream input = source.open();
        if (input == null) throw new MissingSource();
        if (!matches(input, size, sha256)) throw new InvalidCopy();
    }

    static <Document> void place(Folder<Document> folder, String name, long size, String sha256, Source source)
            throws IOException {
        if (alreadyPlaced(folder, name, size, sha256)) return;
        try (InputStream input = source.open()) {
            if (input == null) throw new MissingSource();
            // A retry never opens a partial document left by an earlier attempt.
            Document stage = folder.createFile("oort-" + UUID.randomUUID() + ".oort-part");
            try (OutputStream output = folder.write(stage)) {
                byte[] buffer = new byte[1 << 20];
                long remaining = size;
                int count;
                while ((count = input.read(buffer)) != -1) {
                    if (count > remaining) throw new InvalidCopy();
                    output.write(buffer, 0, count);
                    remaining -= count;
                }
                if (remaining != 0) throw new InvalidCopy();
            }
            if (!matches(folder.read(stage), size, sha256)) throw new InvalidCopy();
            if (alreadyPlaced(folder, name, size, sha256)) return;
            Document published = folder.rename(stage, name);
            if (published == null || !published.equals(folder.findFile(name))) throw new IOException("Rename not confirmed");
            if (!matches(folder.read(published), size, sha256)) throw new InvalidCopy();
        }
    }

    static void requireNoRemoval(Collection<String> previous, Collection<String> retained) throws IOException {
        if (!retained.containsAll(previous)) throw new IOException("Existing data cannot be removed safely");
    }

    private static boolean matches(InputStream stream, long size, String sha256) throws IOException {
        MessageDigest hash;
        try {
            hash = MessageDigest.getInstance("SHA-256");
        } catch (NoSuchAlgorithmException impossible) {
            throw new IllegalStateException(impossible);
        }
        try (InputStream input = stream) {
            byte[] buffer = new byte[1 << 20];
            long remaining = size;
            int count;
            while ((count = input.read(buffer)) != -1) {
                if (count > remaining) return false;
                hash.update(buffer, 0, count);
                remaining -= count;
            }
            if (remaining != 0) return false;
        }
        StringBuilder result = new StringBuilder(64);
        for (byte value : hash.digest()) {
            result.append(Character.forDigit((value & 0xff) >>> 4, 16));
            result.append(Character.forDigit(value & 0xf, 16));
        }
        return sha256.contentEquals(result);
    }
}
