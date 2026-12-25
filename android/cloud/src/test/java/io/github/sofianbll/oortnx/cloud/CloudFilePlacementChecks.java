package io.github.sofianbll.oortnx.cloud;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.Map;

/** Runs with either the cloud module's JVM tests or a plain JDK. All documents are in memory. */
public final class CloudFilePlacementChecks {
    private static final String NAME = "game.bin";
    private static final byte[] GOOD = bytes("abc");
    private static final byte[] OTHER = bytes("xyz");
    private static final String DIGEST = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

    public static void main(String[] args) throws IOException {
        runAll();
        System.out.println("CloudFilePlacement: 11 checks passed with in-memory doubles");
    }

    public static void runAll() throws IOException {
        acceptsOnlyAnExactExistingFile();
        refusesMissingSource();
        verifiesSourceBeforeAnInstall();
        leavesOtherFilesAndAnUnknownPartAlone();
        retriesAfterInterruptedWrite();
        rejectsCorruptedStaging();
        refusesADestinationThatAppearsDuringTheCopy();
        retriesAnUnconfirmedRename();
        rejectsAClaimThatDidNotPublishTheFile();
        rejectsWrongFinalContent();
        refusesRemovalWithoutChangingTheReceipt();
    }

    private static void acceptsOnlyAnExactExistingFile() throws IOException {
        MemoryFolder folder = new MemoryFolder();
        folder.files.put(NAME, OTHER);
        refuses(IOException.class, () -> place(folder, GOOD));
        refuses(IOException.class, () -> place(folder, null));
        equal(OTHER, folder.files.get(NAME));
        folder.files.put(NAME, GOOD);
        CloudFilePlacement.place(folder, NAME, GOOD.length, DIGEST, () -> {
            throw new AssertionError("A verified final must not open the source again");
        });
        check(folder.files.size() == 1, "An already complete operation must not stage another file");
    }

    private static void refusesMissingSource() throws IOException {
        MemoryFolder folder = new MemoryFolder();
        refuses(CloudFilePlacement.MissingSource.class, () -> place(folder, null));
        check(folder.files.isEmpty(), "No source means no new file");
    }

    private static void verifiesSourceBeforeAnInstall() throws IOException {
        CloudFilePlacement.verifySource(() -> new ByteArrayInputStream(GOOD), GOOD.length, DIGEST);
        refuses(CloudFilePlacement.MissingSource.class, () -> CloudFilePlacement.verifySource(() -> null, GOOD.length, DIGEST));
        refuses(CloudFilePlacement.InvalidCopy.class,
                () -> CloudFilePlacement.verifySource(() -> new ByteArrayInputStream(OTHER), GOOD.length, DIGEST));
    }

    private static void leavesOtherFilesAndAnUnknownPartAlone() throws IOException {
        MemoryFolder folder = new MemoryFolder();
        folder.files.put(NAME + ".oort-part", OTHER);
        folder.files.put("somebody-elses-file.bin", OTHER);
        place(folder, GOOD);
        equal(GOOD, folder.files.get(NAME));
        equal(OTHER, folder.files.get(NAME + ".oort-part"));
        equal(OTHER, folder.files.get("somebody-elses-file.bin"));
    }

    private static void retriesAfterInterruptedWrite() throws IOException {
        MemoryFolder folder = new MemoryFolder();
        folder.failWrite = true;
        refuses(IOException.class, () -> place(folder, GOOD));
        check(!folder.files.containsKey(NAME), "A failed write must not appear at the final name");
        String oldStage = folder.files.keySet().iterator().next();
        folder.failWrite = false;
        place(folder, GOOD);
        equal(GOOD, folder.files.get(NAME));
        equal(new byte[] {GOOD[0]}, folder.files.get(oldStage));
    }

    private static void rejectsCorruptedStaging() throws IOException {
        MemoryFolder folder = new MemoryFolder();
        refuses(CloudFilePlacement.InvalidCopy.class, () -> place(folder, OTHER));
        check(!folder.files.containsKey(NAME), "Wrong digest must fail before rename");
    }

    private static void refusesADestinationThatAppearsDuringTheCopy() throws IOException {
        MemoryFolder folder = new MemoryFolder();
        folder.appearAfterStaging = true;
        refuses(IOException.class, () -> place(folder, GOOD));
        equal(OTHER, folder.files.get(NAME));
    }

    private static void retriesAnUnconfirmedRename() throws IOException {
        MemoryFolder folder = new MemoryFolder();
        folder.rename = Rename.NULL_NO_CHANGE;
        refuses(IOException.class, () -> place(folder, GOOD));
        check(!folder.files.containsKey(NAME), "A null rename did not publish");
        folder.rename = Rename.NULL_AFTER_MOVE;
        refuses(IOException.class, () -> place(folder, GOOD));
        equal(GOOD, folder.files.get(NAME));
        place(folder, null); // The next attempt validates the final bytes independently.
    }

    private static void rejectsAClaimThatDidNotPublishTheFile() throws IOException {
        MemoryFolder folder = new MemoryFolder();
        folder.rename = Rename.LIE;
        refuses(IOException.class, () -> place(folder, GOOD));
        check(!folder.files.containsKey(NAME), "A returned identifier is not enough");
    }

    private static void rejectsWrongFinalContent() throws IOException {
        MemoryFolder folder = new MemoryFolder();
        folder.rename = Rename.CORRUPT;
        refuses(CloudFilePlacement.InvalidCopy.class, () -> place(folder, GOOD));
        refuses(IOException.class, () -> place(folder, GOOD));
        equal(OTHER, folder.files.get(NAME)); // A failed retry must not remove or replace it.
    }

    private static void refusesRemovalWithoutChangingTheReceipt() throws IOException {
        java.util.List<String> previous = Collections.singletonList(NAME);
        refuses(IOException.class, () -> CloudFilePlacement.requireNoRemoval(previous, Collections.emptyList()));
        check(previous.equals(Collections.singletonList(NAME)), "The prior receipt still describes the old data");
        CloudFilePlacement.requireNoRemoval(previous, Arrays.asList(NAME, "extra.bin"));
    }

    private static void place(MemoryFolder folder, byte[] source) throws IOException {
        CloudFilePlacement.place(folder, NAME, GOOD.length, DIGEST,
                () -> source == null ? null : new ByteArrayInputStream(source));
    }

    private interface Attempt {
        void run() throws IOException;
    }

    private static void refuses(Class<? extends IOException> type, Attempt attempt) throws IOException {
        try {
            attempt.run();
        } catch (IOException error) {
            if (!type.isInstance(error)) throw error;
            return;
        }
        throw new AssertionError("Expected " + type.getSimpleName());
    }

    private static void check(boolean condition, String reason) {
        if (!condition) throw new AssertionError(reason);
    }

    private static void equal(byte[] expected, byte[] actual) {
        check(Arrays.equals(expected, actual), "The document bytes changed");
    }

    private static byte[] bytes(String text) {
        return text.getBytes(StandardCharsets.UTF_8);
    }

    private enum Rename { NORMAL, NULL_NO_CHANGE, NULL_AFTER_MOVE, LIE, CORRUPT }

    private static final class MemoryFolder implements CloudFilePlacement.Folder<String> {
        final Map<String, byte[]> files = new LinkedHashMap<>();
        Rename rename = Rename.NORMAL;
        boolean failWrite;
        boolean appearAfterStaging;

        @Override public String findFile(String name) {
            return files.containsKey(name) ? name : null;
        }

        @Override public String createFile(String name) {
            check(!files.containsKey(name), "Staging overwrote a file");
            files.put(name, new byte[0]);
            return name;
        }

        @Override public InputStream read(String name) {
            return new ByteArrayInputStream(files.get(name));
        }

        @Override public OutputStream write(String name) {
            return new OutputStream() {
                final ByteArrayOutputStream received = new ByteArrayOutputStream();

                @Override public void write(int value) throws IOException {
                    received.write(value);
                    if (failWrite) throw new IOException("Interrupted");
                }

                @Override public void close() {
                    files.put(name, received.toByteArray());
                    if (appearAfterStaging) files.put(NAME, OTHER);
                }
            };
        }

        @Override public String rename(String staged, String name) {
            check(!files.containsKey(name), "Rename was asked to replace a file");
            if (rename == Rename.NULL_NO_CHANGE) return null;
            if (rename == Rename.LIE) return name;
            byte[] written = files.remove(staged);
            files.put(name, rename == Rename.CORRUPT ? OTHER : written);
            return rename == Rename.NULL_AFTER_MOVE ? null : name;
        }
    }
}
