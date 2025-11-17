program git_back_to;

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

version 0.09 created on 31 august 2025 by Skybuck Flying
+ git-back-to bugfix: contribution number fixed by copieing
  correct GetNextContributionNumber code from git-new-contribution.dpr

version 0.10 created on 27 september 2025 by Skybuck Flying and Gemini (AI).
+ Added support for specifying a remote.

}

{$APPTYPE CONSOLE}

uses
	System.SysUtils,
	System.Classes,
	System.RegularExpressions,
	System.IOUtils,
	Winapi.Windows,
	ActiveX,
	MSXML;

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

function GetBranchVersionDigits: Integer;
var
	XMLDoc: IXMLDOMDocument2;
	Node: IXMLDOMNode;
	ConfigPath: string;
	CoInitResult: HRESULT;
begin
	Result := 4; // Default value
	ConfigPath := ExtractFilePath(ParamStr(0)) + 'SkybuckGitflow.cfg';

	if FileExists(ConfigPath) then
	begin
		// Initialize COM for this thread
		CoInitResult := CoInitialize(nil);
		try
			try
				XMLDoc := CoDOMDocument60.Create;
				if not Assigned(XMLDoc) then
				begin
					raise Exception.Create('Failed to create MSXML 6.0 document');
				end;

				XMLDoc.async := False;
				if not XMLDoc.load(ConfigPath) then
				begin
					// Check for a parse error object before accessing its properties
					if Assigned(XMLDoc.parseError) then
					begin
						raise Exception.Create('XML load failed: ' + XMLDoc.parseError.reason)
					end
					else
					begin
						raise Exception.Create('XML load failed with an unknown error.');
					end;
				end;

				Node := XMLDoc.selectSingleNode('//BranchVersionDigits');
				if Assigned(Node) then
				begin
					Result := StrToIntDef(Node.text, 4);
				end;
			except
				on E: Exception do
				begin
					Writeln('Error processing config file: ', E.Message);
				end;
			end;
		finally
			// *** THE FIX IS HERE ***
			// Release COM objects BEFORE CoUninitialize is called.
			Node := nil;
			XMLDoc := nil;

			// Uninitialize COM only if it was successfully initialized on this call.
			if SUCCEEDED(CoInitResult) then // Use SUCCEEDED for robustness
			begin
				CoUninitialize;
			end;
		end;
	end;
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

function GetGitConfigValue(const ConfigKey: string): string;
var
	Output: TStringList;
begin
	Result := '';
	Output := TStringList.Create;
	try
		if ExecuteCommand('git config ' + ConfigKey, Output) = 0 then
		begin
			if Output.Count > 0 then
			begin
				Result := Trim(Output.Text);
			end;
		end;
	finally
		Output.Free;
	end;
end;

function Slugify(const Input: string): string;
begin
	Result := Input.ToLower;
	Result := TRegEx.Replace(Result, '[^a-z0-9]+', '-');
	Result := TRegEx.Replace(Result, '^-+|-+$', '');
	if Length(Result) > 50 then
	begin
		Result := Copy(Result, 1, 50);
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

function GetNextContributionNumber( const ParaUserPrefix : string; const ParaRemoteName: string; ParaRemoteExists: boolean ) : Integer;
var
	vOutput : TStringList;
	vMaxNum : Integer;
	vMatch : TMatch;
	vNum : Integer;
	vS, vRefs: string;
	vRegex: TRegEx;
begin
	vMaxNum := 0;
	vOutput := TStringList.Create;
	try
		if ParaRemoteExists then
		begin
			ExecuteCommand('git fetch ' + ParaRemoteName + ' --prune', vOutput); // Sync with remote
			vOutput.Clear;
			vRefs := 'refs/heads refs/remotes/' + ParaRemoteName;
		end
		else
		begin
			vRefs := 'refs/heads';
		end;

		if ExecuteCommand('git for-each-ref --format="%(refname:short)" ' + vRefs, vOutput) = 0 then
		begin
			vS := vOutput.Text;
			vRegex := TRegEx.Create('^' + ParaUserPrefix + 'Contribution(\d+)-', [roMultiLine]);
			for vMatch in vRegex.Matches(vS) do
			begin
				if vMatch.Success then
				begin
					vNum := StrToIntDef(vMatch.Groups[1].Value, 0);
					if vNum > vMaxNum then
					begin
						vMaxNum := vNum;
					end;
				end;
			end;
		end;
	finally
		vOutput.Free;
	end;
	Result := vMaxNum + 1;
end;

function TagExists(const ParaTagName: string; const ParaRemoteName: string; ParaRemoteExists: boolean): boolean;
var
	vOutput: TStringList;
begin
	Result := False;
	vOutput := TStringList.Create;
	try
		if ExecuteCommand('git show-ref --verify "refs/tags/' + ParaTagName + '"', vOutput) = 0 then
		begin
			Result := True;
			Exit;
		end;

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

function BranchExists(const ParaBranchName: string; const ParaRemoteName: string; ParaRemoteExists: boolean): boolean;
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
			if ExecuteCommand('git show-ref --verify "refs/remotes/' + ParaRemoteName + '/' + ParaBranchName + '"', vOutput) = 0 then
			begin
				Result := True;
			end;
		end;
	finally
		vOutput.Free;
	end;
end;

var
	vOldTagName, vDescription, vUserPrefix, vSlug, vNewBranchName, vFormatStr, vRemoteName: string;
	vNextNum, vBranchVersionDigits: Integer;
	vOutput: TStringList;
	vRemoteExists: Boolean;
begin
	try
		vBranchVersionDigits := GetBranchVersionDigits;

		if not IsWorkingDirectoryClean then
		begin
			Writeln('Warning: You have uncommitted changes in your working directory.');
			Writeln('');
			Writeln('These changes will be carried over to the new branch.');
		end;

		if (ParamCount < 2) or (ParamCount > 3) then
		begin
			Writeln('Usage: git-back-to [<remote>] <tagname_of_old_commit> "<new_branch_description>"');
			Writeln('Example: git-back-to merged/AI0001Contribution007-OldAPIDesign "Re-evaluate V1 API for performance"');
			Writeln('Example: git-back-to upstream merged/AI0001Contribution007-OldAPIDesign "Re-evaluate V1 API for performance"');
			ExitCode := 1;
			Exit;
		end;

		// Parameter parsing
		if ParamCount = 3 then
		begin
			vRemoteName := ParamStr(1);
			vOldTagName := ParamStr(2);
			vDescription := ParamStr(3);
		end
		else // ParamCount = 2
		begin
			vRemoteName := 'origin';
			vOldTagName := ParamStr(1);
			vDescription := ParamStr(2);
		end;

		vRemoteExists := RemoteExists(vRemoteName);

		vUserPrefix := GetGitConfigValue('user.contributionPrefix');
		if vUserPrefix = '' then
		begin
			vUserPrefix := GetGitConfigValue('user.name');
			if vUserPrefix <> '' then
			begin
				vUserPrefix := TRegEx.Replace(vUserPrefix, '[^a-zA-Z0-9]', '');
			end
			else
			begin
				Writeln('Error: Git user.name or user.contributionPrefix not set.');
				Writeln('Run: git config --global user.name "Your Name"');
				Writeln('Or: git config --global user.contributionPrefix "YourPrefix"');
				ExitCode := 1;
				Exit;
			end;
		end;

		vSlug := Slugify(vDescription);
		if vSlug = '' then
		begin
			Writeln('Error: Description resulted in empty slug.');
			ExitCode := 1;
			Exit;
		end;

		if not TagExists(vOldTagName, vRemoteName, vRemoteExists) then
		begin
			Writeln('Error: Tag ''' + vOldTagName + ''' does not exist locally or on remote ''' + vRemoteName + '''.');
			ExitCode := 1;
			Exit;
		end;

		vNextNum := GetNextContributionNumber(vUserPrefix, vRemoteName, vRemoteExists);
		vFormatStr := Format('%%sContribution%%0.%dd-%%s', [vBranchVersionDigits]);
		vNewBranchName := Format(vFormatStr, [vUserPrefix, vNextNum, vSlug]);

		if BranchExists(vNewBranchName, vRemoteName, vRemoteExists) then
		begin
			Writeln('Error: Branch ''' + vNewBranchName + ''' already exists.');
			ExitCode := 1;
			Exit;
		end;

		vOutput := TStringList.Create;
		try
			Writeln('Creating new branch ''' + vNewBranchName + ''' from tag ''' + vOldTagName + '''...');
			if ExecuteCommand('git checkout -b "' + vNewBranchName + '" "' + vOldTagName + '"', vOutput) <> 0 then
			begin
				Writeln('Error: Failed to create branch from tag.');
				ExitCode := 1;
				Exit;
			end;
			vOutput.Clear;

			if vRemoteExists then
			begin
				Writeln('Pushing ''' + vNewBranchName + ''' to remote ''' + vRemoteName + '''...');
				if ExecuteCommand('git push -u ' + vRemoteName + ' "' + vNewBranchName + '"', vOutput) <> 0 then
				begin
					Writeln('Error: Failed to push branch to ' + vRemoteName + '.');
					ExitCode := 1;
					Exit;
				end;
				vOutput.Clear;
			end;

			Writeln('---');
			Writeln('Calling git-set-active to mark as active...');
			if ExecuteCommand('cmd.exe /c "' + ExtractFilePath(ParamStr(0)) + 'git-set-active.exe" ' + vRemoteName + ' ' + vNewBranchName, vOutput) <> 0 then
			begin
				Writeln('Warning: Could not mark branch active. Run manually: git-set-active ' + vRemoteName + ' ' + vNewBranchName);
			end;
			Writeln(vOutput.Text);
		finally
			vOutput.Free;
		end;

		Writeln('');
		Writeln('Branch ''' + vNewBranchName + ''' successfully created and activated from tag ''' + vOldTagName + '''.');
		Writeln('To upgrade it against latest master, use: git-the-future');

	except
		on E: Exception do
		begin
			Writeln(E.ClassName, ': ', E.Message);
			ExitCode := 1;
		end;
	end;
end.