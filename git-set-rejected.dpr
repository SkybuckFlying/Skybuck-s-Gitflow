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

function RemoteOriginExists: boolean;
var
	Output: TStringList;
begin
	Output := TStringList.Create;
	try
		Result := ExecuteCommand('git remote get-url origin > NUL 2>&1', Output) = 0;
	finally
		Output.Free;
	end;
end;

function BranchExists(const ParaBranchName: string; ParaRemoteExists: boolean): boolean;
var
	vOutput: TStringList;
begin
	Result := False;
	vOutput := TStringList.Create;
	try
		if ExecuteCommand('git show-ref --verify "refs/heads/' + ParaBranchName + '"', vOutput) = 0 then
		begin
			Result := True;
			Exit;
		end;

		if ParaRemoteExists then
		begin
			vOutput.Clear;
			if ExecuteCommand('git show-ref --verify "refs/remotes/origin/' + ParaBranchName + '"', vOutput) = 0 then
			begin
				Result := True;
			end;
		end;
	finally
		vOutput.Free;
	end;
end;

function GetBranchHash(const ParaBranchName: string; ParaRemoteExists: boolean): string;
var
	vOutput: TStringList;
begin
	Result := '';
	vOutput := TStringList.Create;
	try
		if ParaRemoteExists then
		begin
			if ExecuteCommand('git rev-parse "refs/remotes/origin/' + ParaBranchName + '^{commit}"', vOutput) = 0 then
			begin
				Result := Trim(vOutput.Text);
				if Result <> '' then
				begin
					Exit;
				end;
			end;
		end;

		vOutput.Clear;
		if ExecuteCommand('git rev-parse "refs/heads/' + ParaBranchName + '^{commit}"', vOutput) = 0 then
		begin
			Result := Trim(vOutput.Text);
		end;
	finally
		vOutput.Free;
	end;
end;

procedure DeleteTagIfExists(const ParaTagName: string; ParaRemoteExists: boolean);
var
	vOutput: TStringList;
begin
	vOutput := TStringList.Create;
	try
		if ExecuteCommand('git show-ref --verify "refs/tags/' + ParaTagName + '"', vOutput) = 0 then
		begin
			Writeln('Removing existing local tag: ' + ParaTagName + '...');
			vOutput.Clear;
			if ExecuteCommand('git tag -d "' + ParaTagName + '"', vOutput) <> 0 then
			begin
				Writeln('Warning: Failed to delete local tag ' + ParaTagName + '.');
			end;
		end;

		if ParaRemoteExists then
		begin
			vOutput.Clear;
			if ExecuteCommand('git ls-remote --tags origin "refs/tags/' + ParaTagName + '"', vOutput) = 0 then
			begin
				if vOutput.Text <> '' then
				begin
					Writeln('Removing existing remote tag: ' + ParaTagName + '...');
					vOutput.Clear;
					if ExecuteCommand('git push origin --delete "' + ParaTagName + '"', vOutput) <> 0 then
					begin
						Writeln('Warning: Failed to delete remote tag ' + ParaTagName + '.');
					end;
				end;
			end;
		end;
	finally
		vOutput.Free;
	end;
end;

var
	vBranchName, vRejectedTag, vBranchHash: string;
	vOutput: TStringList;
	vRemoteExists: Boolean;
begin
	try
		if ParamCount <> 1 then
		begin
			Writeln('Usage: git-set-rejected <branchname>');
			Writeln('Example: git-set-rejected AI0001Contribution002-ExperimentalAlgorithm');
			ExitCode := 1;
			Exit;
		end;

		vBranchName := ParamStr(1);
		vRejectedTag := 'rejected/' + vBranchName;
		vRemoteExists := RemoteOriginExists;

		if not BranchExists(vBranchName, vRemoteExists) then
		begin
			Writeln('Error: Branch ''' + vBranchName + ''' does not exist locally or remotely.');
			ExitCode := 1;
			Exit;
		end;

		vBranchHash := GetBranchHash(vBranchName, vRemoteExists);
		if vBranchHash = '' then
		begin
			Writeln('Error: Could not determine commit hash for branch ''' + vBranchName + '''.');
			ExitCode := 1;
			Exit;
		end;

		DeleteTagIfExists('active/' + vBranchName, vRemoteExists);
		DeleteTagIfExists('merged/' + vBranchName, vRemoteExists);

		Writeln('Creating rejected tag: ' + vRejectedTag);
		vOutput := TStringList.Create;
		try
			if ExecuteCommand('git tag -f "' + vRejectedTag + '" "' + vBranchHash + '"', vOutput) <> 0 then
			begin
				Writeln('Error: Could not create tag ''' + vRejectedTag + '''');
				ExitCode := 1;
				Exit;
			end;
			vOutput.Clear;

			if vRemoteExists then
			begin
				Writeln('Pushing rejected tag to origin...');
				if ExecuteCommand('git push -f origin "' + vRejectedTag + '"', vOutput) <> 0 then
				begin
					Writeln('Error: Could not push tag ''' + vRejectedTag + ''' to origin');
					ExitCode := 1;
					Exit;
				end;
			end;
		finally
			vOutput.Free;
		end;

		Writeln('');
		Writeln('Branch ' + vBranchName + ' marked as REJECTED.');
		Writeln('Tag ''' + vRejectedTag + ''' added for reference.');

	except
		on E: Exception do
		begin
			Writeln(E.ClassName, ': ', E.Message);
			ExitCode := 1;
		end;
	end;
end.
