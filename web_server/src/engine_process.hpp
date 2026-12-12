#pragma once

#include <cstddef>
#include <string>
#include <vector>

namespace scidweb {

/// A UCI engine child process with pipes to its standard input and output.
///
/// POSIX: fork/exec with close-on-exec pipes. Windows: CreateProcessW with an
/// explicit handle-inheritance list, no console window, and a job object that
/// kills the engine when scid-web exits (Windows does not end child processes
/// with their parent).
///
/// Thread use, as UciManager does it: write() and closeInput() under one lock,
/// read() from one reader thread, terminate() only after that thread has ended.
class EngineProcess {
public:
	EngineProcess() = default;
	~EngineProcess();
	EngineProcess(const EngineProcess&) = delete;
	EngineProcess& operator=(const EngineProcess&) = delete;

	/// Starts `command` (searched on PATH when it has no directory part) with
	/// `args`, in `workdir` when it is not empty. Any previous process must
	/// have been terminated first.
	bool start(const std::string& command, const std::vector<std::string>& args,
	           const std::string& workdir, std::string& errorOut);

	/// True between start() and closeInput()/terminate().
	bool inputOpen() const;

	/// Writes all of `data` to the engine's standard input.
	bool write(const std::string& data);

	/// Waits up to `timeoutMs` for output. Returns the number of bytes read,
	/// 0 on timeout, or -1 once the engine's output has ended.
	long read(char* buf, std::size_t size, int timeoutMs);

	/// Closes the engine's standard input (an engine reading EOF exits).
	void closeInput();

	/// Waits briefly for the engine to exit, then kills it, and releases
	/// everything. Safe to call when nothing is running.
	void terminate();

	/// True while a process started by start() has not been terminated.
	bool started() const;

private:
#if defined(_WIN32)
	void* process_ = nullptr; // HANDLE
	void* stdinWrite_ = nullptr;
	void* stdoutRead_ = nullptr;
#else
	int pid_ = -1;
	int stdinFd_ = -1;
	int stdoutFd_ = -1;
#endif
};

} // namespace scidweb
