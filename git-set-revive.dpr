program git_set_revive;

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

improvements for version 0.10:
+ Added support for specifying a remote.
+ Swapped the <remote> and <branchname> parameters to be more consistent with other git commands (e.g., git push origin master).

}


{$APPTYPE CONSOLE}

uses
	System.SysUtils,
	System.Classes,
	System.IOUtils,
	Winapi.Windows;

function ExecuteCommand(const Command: string; out Output: TStringList): Integer;
var
	SA: TSecurityAttributes;
	SI: TStartupInfo;
	PI: TProcessInformation;
	hRead, hWrite: THandle;
	Buffer: array[0..1023] of AnsiChar;
	BytesRead: DWord;
	Cmd: string;
	FullOutput: AnsiString;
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
		SI.dwFlags := STARTF_USESTDHANDLES or STARTF_USESHOWWINDOW;
		SI.hStdInput := GetStdHandle(STD_INPUT_HANDLE);
		SI.hStdOutput := hWrite;
		SI.hStdError := hWrite;
		SI.wShowWindow := SW_HIDE;

		Cmd := 'cmd.exe /C ' + Command;
		if not CreateProcess(nil, PChar(Cmd), nil, nil, True, 0, nil, nil, SI, PI) then
		begin
			Exit;
		end;

		CloseHandle(hWrite);

		try
			while True do
			begin
				if not ReadFile(hRead, Buffer, SizeOf(Buffer) - 1, BytesRead, nil) or (BytesRead = 0) then
				begin
					break;
				end;
				Buffer[BytesRead] := #0;
				FullOutput := FullOutput + AnsiString(Buffer);
			end;

			WaitForSingleObject(PI.hProcess, INFINITE);
			GetExitCodeProcess(PI.hProcess, Cardinal(Result));
		finally
			CloseHandle(PI.hProcess);
			CloseHandle(PI.hThread);
		end;
	finally
		CloseHandle(hRead);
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

function BranchExists(const ParaBranchName: string; const ParaRemoteName: string; ParaRemoteExists: boolean): boolean;
var
	vOutput: TStringList;
begin
	Result := False;
	vOutput := TStringList.Create;
	try
		// Check for local branch
		if ExecuteCommand('git show-ref --verify "refs/heads/' + ParaBranchName + '"', vOutput) = 0 then
		begin
			Result := True;
			Exit;
		end;

		// Check for remote branch
		if ParaRemoteExists then
		begin
			vOutput.Clear;
			if ExecuteCommand('git show-ref --verify "refs/remotes/' + ParaRemoteName + '/' + ParaBranchName + '"', vOutput) = 0 then
			begin
				Result := True;
			end;
		end;
	finally
		vOutput.Free;
	end;
end;

function HasTag(const ParaTagName: string; const ParaRemoteName: string; ParaRemoteExists: boolean): boolean;
var
	vOutput: TStringList;
begin
	Result := False;
	vOutput := TStringList.Create;
	try
		// Check for local tag
		if ExecuteCommand('git show-ref --verify "refs/tags/' + ParaTagName + '"', vOutput) = 0 then
		begin
			Result := True;
			Exit;
		end;

		// Check for remote tag
		if ParaRemoteExists then
		begin
			vOutput.Clear;
			if ExecuteCommand('git ls-remote --tags ' + ParaRemoteName + ' "refs/tags/' + ParaTagName + '"', vOutput) = 0 then
			begin
				Result := vOutput.Text <> '';
			end;
		end;
	finally
		vOutput.Free;
	end;
end;

procedure DeleteTagIfExists(const ParaTagName: string; const ParaRemoteName: string; ParaRemoteExists: boolean);
var
	vOutput: TStringList;
begin
	vOutput := TStringList.Create;
	try
		// Delete local tag if it exists
		if ExecuteCommand('git show-ref --verify "refs/tags/' + ParaTagName + '"', vOutput) = 0 then
		begin
			Writeln('Removing existing local tag: ' + ParaTagName + '...');
			vOutput.Clear;
			if ExecuteCommand('git tag -d "' + ParaTagName + '"', vOutput) <> 0 then
			begin
				Writeln('Warning: Failed to delete local tag ' + ParaTagName + '.');
			end;
		end;

		// Delete remote tag if it exists
		if ParaRemoteExists then
		begin
			vOutput.Clear;
			// Check if the tag exists on the remote before trying to delete it
			if ExecuteCommand('git ls-remote --tags ' + ParaRemoteName + ' "refs/tags/' + ParaTagName + '"', vOutput) = 0 then
			begin
				if vOutput.Text <> '' then
				begin
					Writeln('Removing existing remote tag: ' + ParaTagName + ' from ' + ParaRemoteName + '...');
					vOutput.Clear;
					if ExecuteCommand('git push ' + ParaRemoteName + ' --delete "' + ParaTagName + '"', vOutput) <> 0 then
					begin
						Writeln('Warning: Failed to delete remote tag ' + ParaTagName + ' from ' + ParaRemoteName + '.');
					end;
				end;
			end;
		end;
	finally
		vOutput.Free;
	end;
end;

var
	vBranchName, vRemoteName: string;
	vHasTag: boolean;
	vOutput: TStringList;
	vRemoteExists: Boolean;
begin
	try
		if (ParamCount < 1) or (ParamCount > 2) then
		begin
			Writeln('Usage: git-set-revive [<remote>] <branchname>');
			Writeln('Description: Revives a branch that was marked as merged or rejected.');
			Writeln('');
			Writeln('Parameters:');
			Writeln('  [<remote>]      Optional. The name of the remote to use (defaults to ''origin'').');
			Writeln('  <branchname>    The name of the branch to revive.');
			Writeln('');
			Writeln('Examples:');
			Writeln('  git-set-revive SkybuckContribution005-BugfixRethink');
			Writeln('  git-set-revive upstream feature/some-old-feature');
			ExitCode := 1;
			Exit;
		end;

		if ParamCount = 2 then
		begin
			vRemoteName := ParamStr(1);
			vBranchName := ParamStr(2);
		end
		else // ParamCount = 1
		begin
			// Check if the user accidentally provided a remote instead of a branch.
			if RemoteExists(ParamStr(1)) then
			begin
				Writeln('Error: Missing <branchname> parameter.');
				Writeln('It looks like you provided a remote name (' + ParamStr(1) + ') but no branch name.');
				Writeln('Usage: git-set-revive [<remote>] <branchname>');
				ExitCode := 1;
				Exit;
			end;

			vRemoteName := 'origin';
			vBranchName := ParamStr(1);
		end;

		// Check if the specified remote exists.
		vRemoteExists := RemoteExists(vRemoteName);

		// If a remote is involved, fetch to ensure we have the latest information.
		if vRemoteExists then
		begin
			Writeln('Fetching from remote ''' + vRemoteName + ''' to get latest tag information...');
			vOutput := TStringList.Create;
			try
				if ExecuteCommand('git fetch ' + vRemoteName, vOutput) <> 0 then
				begin
					Writeln('Warning: "git fetch ' + vRemoteName + '" failed. Proceeding with local data, but it might be stale.');
					Writeln(vOutput.Text);
				end;
			finally
				vOutput.Free;
			end;
		end;

		if not BranchExists(vBranchName, vRemoteName, vRemoteExists) then
		begin
			if vRemoteExists then
				Writeln('Error: Branch ''' + vBranchName + ''' does not exist locally or on remote ''' + vRemoteName + '''.')
			else
				Writeln('Error: Branch ''' + vBranchName + ''' does not exist locally (and no remote was specified/found).');
			ExitCode := 1;
			Exit;
		end;

		vHasTag := HasTag('merged/' + vBranchName, vRemoteName, vRemoteExists) or HasTag('rejected/' + vBranchName, vRemoteName, vRemoteExists);

		if not vHasTag then
		begin
			Writeln('Error: Branch ''' + vBranchName + ''' is not marked as merged or rejected.');
			Writeln('If it''s active, run: git-set-active ' + vBranchName);
			ExitCode := 1;
			Exit;
		end;

		Writeln('Attempting to revive branch ''' + vBranchName + '''...');

		DeleteTagIfExists('merged/' + vBranchName, vRemoteName, vRemoteExists);
		DeleteTagIfExists('rejected/' + vBranchName, vRemoteName, vRemoteExists);

		Writeln('---');
		Writeln('Calling git-set-active to apply active tag...');
		vOutput := TStringList.Create;
		try
			if ExecuteCommand('cmd.exe /c "' + ExtractFilePath(ParamStr(0)) + 'git-set-active.exe" ' + vRemoteName + ' ' + vBranchName, vOutput) <> 0 then
			begin
				Writeln(vOutput.Text);
				Writeln('Error: git-set-active failed. Try running manually: git-set-active ' + vRemoteName + ' ' + vBranchName);
				ExitCode := 1;
				Exit;
			end;
			Writeln(vOutput.Text);
		finally
			vOutput.Free;
		end;


		Writeln('');
		Writeln('Branch ' + vBranchName + ' successfully REVIVED and marked as ACTIVE.');
		Writeln('This does not rebase history onto master.');
		Writeln('To switch to it: git checkout ' + vBranchName);

	except
		on E: Exception do
		begin
			Writeln(E.ClassName, ': ', E.Message);
			ExitCode := 1;
		end;
	end;
end.