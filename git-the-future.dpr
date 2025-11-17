program git_the_future;

{

Skybuck's GitFlow

version 0.08 created on 29 august 2025 by Skybuck Flying and Gemini (AI) and Co-Pilot (AI).

credits:

Almost all code by Google Gemini 2.5 Pro.
GetBranchVersionDigits code by Microsoft Co-Pilot.
Software Idea and Prompting and Overwatching the AI: Skybuck Flying.

improvements for version 0.08:
+ local git support
+ better contribution number

Delphi code developed for Delphi 12.3 and Windows 11.

The number of digits for contribution version number can be specified/changed
by creating an xml file as follows:

Create a file with filename: SkybuckGitFlow.cfg

Put the following contents inside of it:

<?xml version="1.0" encoding="UTF-8"?>
<SkybuckGitFlow>
    <BranchVersionDigits>4</BranchVersionDigits>
</SkybuckGitFlow>

The number 4 can be changed to any other number of digits.

(GitHub supports branch names up to 255 bytes so beware).

(The tools will look for this cfg in their current folder and use it, if it's not
there then it will default to 4 digits for contribution version number).

(
Even after the number of digits has been changed the software
will do it's best to increment the version number,
this may or may not be desireable,
so you may want to configure it first ;)
)

version 0.10 created on 27 september 2025 by Skybuck Flying and Gemini (AI).
+ Added support for specifying a remote.

}


{$APPTYPE CONSOLE}

uses
	System.SysUtils,
	System.Classes,
	System.IOUtils,
	Winapi.Windows;

function ExecuteCommand(const Command: string; out Output: TStringList; PassThrough: Boolean = False): Integer;
var
	SA: TSecurityAttributes;
	SI: TStartupInfo;
	PI: TProcessInformation;
	hRead, hWrite: THandle;
	Buffer: array[0..1023] of AnsiChar;
	BytesRead: DWord;
	Cmd: string;
	FullOutput: AnsiString;
	StdOut, StdErr: THandle;
begin
	Output := TStringList.Create;
	Result := -1;
	FullOutput := '';

	SA.nLength := SizeOf(TSecurityAttributes);
	SA.bInheritHandle := True;
	SA.lpSecurityDescriptor := nil;

	if not CreatePipe(hRead, hWrite, @SA, 0) then
	begin
		Exit;
	end;

	try
		FillChar(SI, SizeOf(TStartupInfo), 0);
		SI.cb := SizeOf(TStartupInfo);

		if PassThrough then
		begin
			StdOut := GetStdHandle(STD_OUTPUT_HANDLE);
			StdErr := GetStdHandle(STD_ERROR_HANDLE);
			SI.dwFlags := STARTF_USESTDHANDLES;
			SI.hStdInput := GetStdHandle(STD_INPUT_HANDLE);
			SI.hStdOutput := StdOut;
			SI.hStdError := StdErr;
		end
		else
		begin
			SI.dwFlags := STARTF_USESTDHANDLES or STARTF_USESHOWWINDOW;
			SI.hStdInput := GetStdHandle(STD_INPUT_HANDLE);
			SI.hStdOutput := hWrite;
			SI.hStdError := hWrite;
			SI.wShowWindow := SW_HIDE;
		end;

		Cmd := 'cmd.exe /C ' + Command;
		if not CreateProcess(nil, PChar(Cmd), nil, nil, True, 0, nil, nil, SI, PI) then
		begin
			Exit;
		end;

		if not PassThrough then
		begin
			CloseHandle(hWrite);
		end;

		try
			if not PassThrough then
			begin
				while True do
				begin
					if not ReadFile(hRead, Buffer, SizeOf(Buffer) - 1, BytesRead, nil) or (BytesRead = 0) then
					begin
						break;
					end;
					Buffer[BytesRead] := #0;
					FullOutput := FullOutput + AnsiString(Buffer);
				end;
			end;

			WaitForSingleObject(PI.hProcess, INFINITE);
			GetExitCodeProcess(PI.hProcess, Cardinal(Result));
		finally
			CloseHandle(PI.hProcess);
			CloseHandle(PI.hThread);
		end;
	finally
		if not PassThrough then
		begin
			CloseHandle(hRead);
		end;
	end;
	Output.Text := string(FullOutput);
end;

function RemoteExists(const ParaRemoteName: string): boolean;
var
	Output: TStringList;
begin
	Output := TStringList.Create;
	try
		Result := ExecuteCommand('git remote get-url ' + ParaRemoteName + ' > NUL 2>&1', Output) = 0;
	finally
		Output.Free;
	end;
end;

function GetCurrentBranch: string;
var
	vOutput: TStringList;
begin
	Result := '';
	vOutput := TStringList.Create;
	try
		if ExecuteCommand('git rev-parse --abbrev-ref HEAD', vOutput) = 0 then
		begin
			Result := Trim(vOutput.Text);
		end;
	finally
		vOutput.Free;
	end;
end;

function IsWorkingDirectoryClean: boolean;
var
	Output: TStringList;
begin
	Result := False;
	Output := TStringList.Create;
	try
		// This command returns output only if there are changes
		if ExecuteCommand('git status --porcelain', Output) = 0 then
		begin
			Result := Trim(Output.Text) = '';
		end;
	finally
		Output.Free;
	end;
end;

var
	vCurrentBranch, vRemoteName: string;
	vRebaseStatus: Integer;
	vOutput: TStringList;
	vRemoteExists: Boolean;
begin
	try
		if ParamCount > 1 then
		begin
			Writeln('Usage: git-the-future [<remote>]');
			Writeln('Description: Rebases the current feature branch onto the latest master from a remote.');
			Writeln('');
			Writeln('Parameters:');
			Writeln('  [<remote>]      Optional. The name of the remote to use (defaults to ''origin'').');
			Writeln('');
			Writeln('Examples:');
			Writeln('  git-the-future');
			Writeln('  git-the-future upstream');
			ExitCode := 1;
			Exit;
		end;

		if ParamCount = 1 then
		begin
			vRemoteName := ParamStr(1);
		end
		else
		begin
			vRemoteName := 'origin';
		end;

		vCurrentBranch := GetCurrentBranch;

		if not IsWorkingDirectoryClean then
		begin
			Writeln('Warning: You have uncommitted changes in your working directory.');
			Writeln('');
			Writeln('These changes will be carried over to ''master'' and then back to your branch ''' + vCurrentBranch + '''.');
		end;

		if (vCurrentBranch = '') or (vCurrentBranch = 'HEAD') then
		begin
			Writeln('Error: You are not on a branch (detached HEAD). Checkout a branch first.');
			ExitCode := 1;
			Exit;
		end;

		if vCurrentBranch.ToLower = 'master' then
		begin
			Writeln('Error: You''re on ''master''. This command is meant for feature branches.');
			ExitCode := 1;
			Exit;
		end;

		Writeln('Preparing to rebase branch ''' + vCurrentBranch + ''' onto latest ''master'' from remote ''' + vRemoteName + '''...');

		vOutput := TStringList.Create;
		try
			vRemoteExists := RemoteExists(vRemoteName);

			Writeln('Updating ''master''...');
			if ExecuteCommand('git checkout master', vOutput) <> 0 then
			begin
				Writeln('Error: Could not checkout master.');
				ExitCode := 1;
				Exit;
			end;
			vOutput.Clear;

			if vRemoteExists then
			begin
				if ExecuteCommand('git pull ' + vRemoteName + ' master', vOutput) <> 0 then
				begin
					Writeln('Warning: Could not pull from ' + vRemoteName + ' master. Continuing with local master.');
				end;
				vOutput.Clear;
			end;

			if ExecuteCommand('git checkout "' + vCurrentBranch + '"', vOutput) <> 0 then
			begin
				Writeln('Error: Could not checkout back to ''' + vCurrentBranch + '''.');
				ExitCode := 1;
				Exit;
			end;
			vOutput.Clear;

			Writeln('');
			Writeln('Starting rebase of ''' + vCurrentBranch + ''' onto ''master''...');
			Writeln('----------------------------------------');

			vRebaseStatus := ExecuteCommand('git rebase master', vOutput, True);

			if vRebaseStatus = 0 then
			begin
				Writeln('----------------------------------------');
				Writeln('Rebase completed successfully!');
				Writeln('Your branch ''' + vCurrentBranch + ''' is now on top of master.');
				if vRemoteExists then
				begin
					Writeln('To update remote:');
					Writeln('    git push --force-with-lease ' + vRemoteName + ' ' + vCurrentBranch);
				end;
			end
			else if vRebaseStatus = 1 then
			begin
				Writeln('----------------------------------------');
				Writeln('Rebase paused due to conflicts.');
				Writeln('Resolve conflicts manually, then run:');
				Writeln('    git add .');
				Writeln('    git rebase --continue');
				Writeln('Or to abort:');
				Writeln('    git rebase --abort');
				ExitCode := 1;
			end
			else
			begin
				Writeln('----------------------------------------');
				Writeln('Rebase failed with unexpected exit code: ' + IntToStr(vRebaseStatus));
				ExitCode := 1;
			end;
		finally
			vOutput.Free;
		end;

	except
		on E: Exception do
		begin
			Writeln(E.ClassName, ': ', E.Message);
			ExitCode := 1;
		end;
	end;
end.
