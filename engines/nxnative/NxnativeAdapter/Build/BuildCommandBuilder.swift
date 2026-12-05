import Foundation
import OortLibrary

public enum BuildCommandBuilder {
    public static func make(
        repo: URL,
        toolchain: EngineToolchain,
        workspace: URL,
        workDir: URL? = nil,
        keys: URL?,
        output: URL,
        developerDir: URL,
        appName: String? = nil,
        bundleId: String? = nil,
        language: String? = nil,
        gpu: String? = nil,
        envFile: URL? = nil,
        motion: Bool? = nil,
        romfsMode: String? = nil,
        titleId: String? = nil,
        programIndex: Int? = nil,
        packageVersion: String? = nil,
        allowUntestedToolchain: Bool = false,
        nextendoClientID: String? = nil,
        codeModsFolder: URL? = nil,
        extraArguments: [String] = []
    ) -> BuildCommand {
        var args = [
            repo.appendingPathComponent("scripts/build_ipa_from_nsp.py").path,
            workspace.path,
            "--platform", "mac-app",
            "--progress", "json",
            "-o", output.path,
            "--keep-extracted",
        ]
        if let keys { args += ["-k", keys.path] }
        if let workDir { args += ["--work-dir", workDir.path] }
        if let titleId { args += ["--title-id", titleId] }
        if let programIndex { args += ["--program", String(programIndex)] }
        if let packageVersion { args += ["-p", packageVersion] }
        if let appName, !appName.isEmpty { args += ["--app-name", appName] }
        if let bundleId, !bundleId.isEmpty { args += ["--bundle-id", bundleId] }
        if let language, !language.isEmpty { args += ["-l", language] }
        if let gpu, !gpu.isEmpty { args += ["--gpu", gpu] }
        if let envFile { args += ["--env-file", envFile.path] }
        if let motion { args.append(motion ? "--motion" : "--no-motion") }
        if let romfsMode, !romfsMode.isEmpty { args += ["--romfs", romfsMode] }
        // Since nxnative 4f24ce6 the engine itself refuses a non-certified
        // Metal compiler unless this flag is present. Keep it tied to the
        // app's explicit, persisted override.
        if allowUntestedToolchain { args.append("--allow-other-metal") }
        if let codeModsFolder { args += ["--mods", codeModsFolder.path] }
        args += extraArguments.filter { $0 != NextendoLaunch.buildFlag }

        var env = toolchain.environment(base: ProcessInfo.processInfo.environment, developerDir: developerDir)
        env["PYTHONUNBUFFERED"] = "1"
        env[NextendoLaunch.clientIDKey] = nil
        if let nextendoClientID, NextendoAuthorization.validClientID(nextendoClientID),
           NextendoLaunch.engineSupportsBuild(at: repo) {
            args.append(NextendoLaunch.buildFlag)
            env[NextendoLaunch.clientIDKey] = nextendoClientID
        }
        return BuildCommand(executable: toolchain.python, arguments: args,
                            environment: env, workingDirectory: repo)
    }
}

public extension BuildCommand {
    var requestsNextendo: Bool { arguments.contains(NextendoLaunch.buildFlag) }

    /// Nextendo is never needed to build. A build Nextendo stopped (no network, silent server, no verified patch)
    /// runs once more without its online parts; the game then plays offline and on the local network.
    func retryWithoutNextendo(after result: BuildResult) -> BuildCommand? {
        guard requestsNextendo, !result.success, !result.cancelled, result.heldApp == nil,
              let data = try? Data(contentsOf: result.logURL),
              PortingFailureClassifier.isNextendoFailure(log: String(decoding: data, as: UTF8.self)) else { return nil }
        var command = self
        command.arguments.removeAll { $0 == NextendoLaunch.buildFlag }
        command.environment[NextendoLaunch.clientIDKey] = nil
        return command
    }
}
