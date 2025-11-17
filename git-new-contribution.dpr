program git_new_contribution;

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

version 0.10 created on 27 september 2025 by Skybuck Flying and Gemini (AI).

improvements for version 0.10:
+ Added support for specifying a remote.

)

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

function ExecuteCommand( const ParaCommand : string; out ParaOutput : TStringList ) : Integer;
var
	vSA : TSecurityAttributes;
	vSI : TStartupInfo;
	vPI : TProcessInformation;
	vhRead, vhWrite : THandle;
	vBuffer : array[0..255] of AnsiChar;
	vBytesRead : DWord;
	vCmd : string;
begin
	ParaOutput := TStringList.Create;
	Result := -1;

	vSA.nLength := SizeOf(TSecurityAttributes);
	vSA.bInheritHandle := True;
	vSA.lpSecurityDescriptor := nil;

	if not CreatePipe(vhRead, vhWrite, @vSA, 0) then
	begin
		Exit;
	end;

	FillChar(vSI, SizeOf(TStartupInfo), 0);
	vSI.cb := SizeOf(TStartupInfo);
	vSI.dwFlags := STARTF_USESTDHANDLES or STARTF_USESHOWWINDOW;
	vSI.hStdInput := GetStdHandle(STD_INPUT_HANDLE);
	vSI.hStdOutput := vhWrite;
	vSI.hStdError := vhWrite;
	vSI.wShowWindow := SW_HIDE;

	vCmd := 'cmd.exe /C ' + ParaCommand;
	if not CreateProcess(nil, PChar(vCmd), nil, nil, True, 0, nil, nil, vSI, vPI) then
	begin
		CloseHandle(vhRead);
		CloseHandle(vhWrite);
		Exit;
	end;

	CloseHandle(vhWrite);

	while True do
	begin
		if not ReadFile(vhRead, vBuffer, SizeOf(vBuffer) - 1, vBytesRead, nil) or (vBytesRead = 0) then
		begin
			break;
		end;
		vBuffer[vBytesRead] := #0;
		ParaOutput.Add(string(vBuffer));
	end;

	WaitForSingleObject(vPI.hProcess, INFINITE);
	GetExitCodeProcess(vPI.hProcess, Cardinal(Result));

	CloseHandle(vhRead);
	CloseHandle(vPI.hProcess);
	CloseHandle(vPI.hThread);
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
					Result := Abs(StrToIntDef(Node.text, 4));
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

function GetGitConfigValue( const ParaConfigKey : string ) : string;
var
	vOutput : TStringList;
begin
	Result := '';
	vOutput := TStringList.Create;
	try
		if ExecuteCommand('git config ' + ParaConfigKey, vOutput) = 0 then
		begin
			if vOutput.Count > 0 then
			begin
				Result := Trim(vOutput.Text);
			end;
		end;
	finally
		vOutput.Free;
	end;
end;

function Slugify( const ParaInput : string ) : string;
begin
	Result := ParaInput.ToLower;
	Result := TRegEx.Replace(Result, '[^a-z0-9]+', '-');
	Result := TRegEx.Replace(Result, '^-+|-+$', '');
	if Length(Result) > 50 then
	begin
		Result := Copy(Result, 1, 50);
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
		end else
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
	vDescription, vUserPrefix, vSlug, vNewBranchName, vFormatStr, vRemoteName: string;
	vNextNum, vBranchVersionDigits: Integer;
	vOutput : TStringList;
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

		// Default remote
		vRemoteName := 'origin';

		if (ParamCount < 1) or (ParamCount > 3) then
		begin
			Writeln('Usage: git-new-contribution [<remote>] [<UserPrefix>] "<Description/Goal...>"');
			Writeln('Error: Incorrect number of parameters.');
			ExitCode := 1;
			Exit;
		end;

		// Parse parameters from right to left
		vDescription := ParamStr(ParamCount);

		if ParamCount = 3 then
		begin
			vRemoteName := ParamStr(1);
			vUserPrefix := ParamStr(2);
		end
		else if ParamCount = 2 then
		begin
			// Check if the first parameter is a remote or a user prefix.
			// This is a heuristic. It assumes user prefixes don't conflict with remote names.
			if RemoteExists(ParamStr(1)) then
			begin
				vRemoteName := ParamStr(1);
				vUserPrefix := ''; // Will be fetched from config later
			end
			else
			begin
				vUserPrefix := ParamStr(1);
				// vRemoteName remains 'origin'
			end;
		end
		else // ParamCount = 1
		begin
			// vRemoteName remains 'origin'
			vUserPrefix := ''; // Will be fetched from config later
		end;

		if vUserPrefix = '' then
		begin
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
					Writeln('Error: User prefix not provided and not found in git config.');
					ExitCode := 1;
					Exit;
				end;
			end;
		end;

		vSlug := Slugify(vDescription);
		if vSlug = '' then
		begin
			Writeln('Error: Description resulted in empty slug.');
			ExitCode := 1;
			Exit;
		end;

		vOutput := TStringList.Create;
		try
			vRemoteExists := RemoteExists(vRemoteName);

			Writeln('Switching to master branch...');
			if ExecuteCommand('git checkout master', vOutput) <> 0 then
			begin
				Writeln('Error: Failed to checkout master.');
				Writeln(vOutput.Text);
				ExitCode := 1;
				Exit;
			end;
			vOutput.Clear;

			if vRemoteExists then
			begin
				Writeln('Fetching latest master from ' + vRemoteName + '...');
				if ExecuteCommand('git pull ' + vRemoteName + ' master', vOutput) <> 0 then
				begin
					Writeln('Warning: Failed to pull latest master. Proceeding with local master.');
					Writeln(vOutput.Text);
				end;
				vOutput.Clear;
			end;

			vNextNum := GetNextContributionNumber(vUserPrefix, vRemoteName, vRemoteExists);
			vFormatStr := Format('%%sContribution%%0.%dd-%%s', [vBranchVersionDigits]);
			vNewBranchName := Format(vFormatStr, [vUserPrefix, vNextNum, vSlug]);

			if ExecuteCommand('git show-ref --verify refs/heads/' + vNewBranchName, vOutput) = 0 then
			begin
				Writeln('Error: Local branch already exists.');
				ExitCode := 1;
				Exit;
			end;
			vOutput.Clear;

			Writeln('Creating new branch: ' + vNewBranchName);
			if ExecuteCommand('git checkout -b ' + vNewBranchName + ' master', vOutput) <> 0 then
			begin
				Writeln('Error: Failed to create local branch.');
				Writeln(vOutput.Text);
				ExitCode := 1;
				Exit;
			end;
			vOutput.Clear;

			if vRemoteExists then
			begin
				Writeln('Pushing new branch to ' + vRemoteName + '...');
				if ExecuteCommand('git push -u ' + vRemoteName + ' ' + vNewBranchName, vOutput) <> 0 then
				begin
					Writeln('Error: Failed to push new branch.');
					Writeln(vOutput.Text);
					ExitCode := 1;
					Exit;
				end;
				vOutput.Clear;
			end;

			if ExecuteCommand('cmd.exe /c "' + ExtractFilePath(ParamStr(0)) + 'git-set-active.exe" ' + vRemoteName + ' ' + vNewBranchName, vOutput) <> 0 then
			begin
				Writeln('Warning: Failed to mark branch active.');
				Writeln(vOutput.Text);
			end;
			vOutput.Clear;

			Writeln('');
			Writeln('Successfully created and activated new contribution branch:');
			Writeln('-> **' + vNewBranchName + '**');
			Writeln('You are now on this branch. Start coding!');
		finally
			vOutput.Free;
		end;
	except
		on E : Exception do
		begin
			Writeln(E.ClassName, ': ', E.Message);
			ExitCode := 1;
		end;
	end;
end.