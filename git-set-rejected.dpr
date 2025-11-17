program git_set_rejected;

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
+ Allow rejecting of remote branches by using two parameters [<remote>] <branchname>
+ Swapped the <remote> and <branchname> parameters to be more consistent with other git commands (e.g., git push origin master).
+ Added a check to prevent accidentally treating a remote name as a branch name if the branch name is omitted.
+ The tool now more robustly handles rejecting remote branches directly.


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

function GetBranchHash(const ParaBranchName: string; const ParaRemoteName: string; ParaRemoteExists: boolean): string;
var
	vOutput: TStringList;
begin
	Result := '';
	vOutput := TStringList.Create;
	try
		// First, try to get the hash from the remote branch as it's the most likely source of truth for a coordinator
		if ParaRemoteExists then
		begin
			if ExecuteCommand('git rev-parse "refs/remotes/' + ParaRemoteName + '/' + ParaBranchName + '^{commit}"', vOutput) = 0 then
			begin
				Result := Trim(vOutput.Text);
				if Result <> '' then
				begin
					Exit;
				end;
			end;
		end;

		// If remote branch not found or hash not retrieved, try the local branch
		vOutput.Clear;
		if ExecuteCommand('git rev-parse "refs/heads/' + ParaBranchName + '^{commit}"', vOutput) = 0 then
		begin
			Result := Trim(vOutput.Text);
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
	vBranchName, vRemoteName, vRejectedTag, vBranchHash: string;
	vOutput: TStringList;
	vRemoteExists: Boolean;
begin
	try
		if (ParamCount < 1) or (ParamCount > 2) then
		begin
			Writeln('Usage: git-set-rejected [<remote>] <branchname>');
			Writeln('Description: Marks a branch as rejected by creating a tag.');
			Writeln('             This works for local branches or remote branches without needing to check them out.');
			Writeln('');
			Writeln('Parameters:');
			Writeln('  [<remote>]      Optional. The name of the remote to use (defaults to ''origin'').');
			Writeln('  <branchname>    The name of the branch to reject.');
			Writeln('');
			Writeln('Examples:');
			Writeln('  git-set-rejected AI0001Contribution002-ExperimentalAlgorithm');
			Writeln('  git-set-rejected upstream feature/new-login-flow');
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
				Writeln('Usage: git-set-rejected [<remote>] <branchname>');
				ExitCode := 1;
				Exit;
			end;

			vRemoteName := 'origin';
			vBranchName := ParamStr(1);
		end;

		vRejectedTag := 'rejected/' + vBranchName;

		// Check if the specified remote exists.
		vRemoteExists := RemoteExists(vRemoteName);

		// If a remote is involved, fetch to ensure we have the latest information.
		if vRemoteExists then
		begin
			Writeln('Fetching from remote ''' + vRemoteName + ''' to get latest branch information...');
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

		vBranchHash := GetBranchHash(vBranchName, vRemoteName, vRemoteExists);
		if vBranchHash = '' then
		begin
			Writeln('Error: Could not determine commit hash for branch ''' + vBranchName + '''.');
			ExitCode := 1;
			Exit;
		end;

		// Clean up other state tags if they exist
		DeleteTagIfExists('active/' + vBranchName, vRemoteName, vRemoteExists);
		DeleteTagIfExists('merged/' + vBranchName, vRemoteName, vRemoteExists);

		Writeln('Creating rejected tag: ' + vRejectedTag + ' for commit ' + vBranchHash);
		vOutput := TStringList.Create;
		try
			// Create the tag locally, forcing replacement if it exists
			if ExecuteCommand('git tag -f "' + vRejectedTag + '" "' + vBranchHash + '"', vOutput) <> 0 then
			begin
				Writeln('Error: Could not create tag ''' + vRejectedTag + '''');
				Writeln(vOutput.Text);
				ExitCode := 1;
				Exit;
			end;
			vOutput.Clear;

			// Push the tag to the remote if it exists
			if vRemoteExists then
			begin
				Writeln('Pushing rejected tag to ' + vRemoteName + '...');
				if ExecuteCommand('git push -f ' + vRemoteName + ' "refs/tags/' + vRejectedTag + '"', vOutput) <> 0 then
				begin
					Writeln('Error: Could not push tag ''' + vRejectedTag + ''' to ' + vRemoteName);
					Writeln(vOutput.Text);
					ExitCode := 1;
					Exit;
				end;
			end;
		finally
			vOutput.Free;
		end;

		Writeln('');
		Writeln('Branch ''' + vBranchName + ''' successfully marked as REJECTED.');
		Writeln('Tag ''' + vRejectedTag + ''' now points to its last commit.');

	except
		on E: Exception do
		begin
			Writeln(E.ClassName, ': ', E.Message);
			ExitCode := 1;
		end;
	end;
end.
