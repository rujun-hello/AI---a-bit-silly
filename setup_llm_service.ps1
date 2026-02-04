<#
.SYNOPSIS
    本地AI助手部署脚本 - 支持Ollama v0.1.31+版本
.DESCRIPTION
    自动部署基于Ollama的本地LLM服务，包含完整的端口管理和健康检查，并启动Gradio界面
.NOTES
    文件名: setup_llm_service.ps1
    要求: PowerShell 7.0+, Ollama v0.1.31+
#>

param(
    [switch]$PassThru = $false,
    [int]$ServerPort = 11434,  # 默认端口
    [string]$WorkDir = "E:\play\example01",
    [string]$ModelName = "deepseek-r1:7b",
    [int]$MaxRetries = 10,     # 增加重试次数
    [int]$RetryDelay = 2
)

# 配置信息
$script:Config = @{
    WorkDir        = $WorkDir
    LogDirectory   = Join-Path $WorkDir "logs"
    ServerPort     = $ServerPort
    ModelName      = $ModelName
    MaxRetries     = $MaxRetries
    RetryDelay     = $RetryDelay
    OllamaExe      = "ollama.exe"
}

# 服务状态跟踪
$script:OllamaServiceInfo = @{
    ProcessId = $null
    IsRunning = $false
    StartTime = $null
    Port      = $Config.ServerPort
}

# 初始化日志系统
function Initialize-Logger {
    param(
        [string]$LogName = "transcript_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
    )
    
    if (!(Test-Path $Config.LogDirectory)) {
        New-Item -Path $Config.LogDirectory -ItemType Directory -Force | Out-Null
    }
    
    $logFile = Join-Path $Config.LogDirectory $LogName
    Start-Transcript -Path $logFile -Append -NoClobber
    Write-Host "&#128220; 开始记录会话日志至: $logFile" -ForegroundColor Cyan
}

# 检查Ollama是否可用
function Test-OllamaAvailable {
    try {
        $result = & $Config.OllamaExe --version
        if ($result -like "*error*") {
            throw "Ollama未正确安装或不在PATH中"
        }
        return $true
    }
    catch {
        Write-Error "&#10060; Ollama检查失败: $($_.Exception.Message)"
        return $false
    }
}

# 启动Ollama服务（带正确的端口配置）
function Start-OllamaService {
    param(
        [switch]$PassThru = $false
    )
    
    try {
        # 清除可能存在的环境变量
        Remove-Item Env:\OLLAMA_HOST -ErrorAction SilentlyContinue
        Remove-Item Env:\OLLAMA_PORT -ErrorAction SilentlyContinue
        
        # 设置正确的环境变量
        $env:OLLAMA_HOST = "http://127.0.0.1:$($Config.ServerPort)"
        $env:OLLAMA_PORT = "$($Config.ServerPort)"
        $env:OLLAMA_LOG_LEVEL = "debug"
        
        # 检查是否有已运行的实例
        $existingProcess = Get-Process ollama -ErrorAction SilentlyContinue
        if ($existingProcess) {
            Write-Warning "&#9888;? 发现正在运行的Ollama进程 (PID: $($existingProcess.Id))"
            if (!$PassThru) {
                return @{ Success = $true; ProcessId = $existingProcess.Id }
            }
        }
        
        # 启动新实例
        Write-Host "&#128640; 启动Ollama服务 (端口: $($Config.ServerPort))..." -ForegroundColor Green
        $process = Start-Process -FilePath $Config.OllamaExe -ArgumentList "serve" -NoNewWindow -PassThru
        
        if ($process) {
            $serviceInfo = @{
                ProcessId = $process.Id
                IsRunning = $true
                StartTime = Get-Date
                Port      = $Config.ServerPort
            }
            
            $script:OllamaServiceInfo = $serviceInfo
            Write-Host "&#9989; Ollama服务已启动 (PID: $($process.Id), 端口: $($Config.ServerPort))" -ForegroundColor Green
            
            if ($PassThru) {
                return @{ Success = $true; ServiceInfo = $serviceInfo }
            }
            
            # 等待服务就绪
            Start-Sleep -Seconds 3
            return @{ Success = $true; ProcessId = $process.Id }
        }
        else {
            throw "无法启动Ollama服务"
        }
    }
    catch {
        Write-Error "&#128161; 启动失败: $($_.Exception.Message)"
        if ($PassThru) {
            return @{ Success = $false; Error = $_.Exception.Message }
        }
        exit 1
    }
}

# 改进的健康检查函数（支持自定义端点）
function Test-OllamaHealth {
    param(
        [int]$RetryCount = 0,
        [int]$Delay = 2,
        [string]$Endpoint = "api/tags"
    )
    
    $baseUrl = "http://localhost:$($Config.ServerPort)/$Endpoint"
    
    for ($i = 0; $i -lt $RetryCount; $i++) {
        try {
            Write-Host "&#128269; 第$($i+1)/$RetryCount次健康检查..." -NoNewline
            $response = Invoke-RestMethod -Uri $baseUrl -TimeoutSec 10
            
            if ($response) {
                Write-Host " &#9989; 成功" -ForegroundColor Green
                return @{ Success = $true; Response = $response }
            }
        }
        catch {
            Write-Host " &#9203; 失败，重试中..." -ForegroundColor Yellow
            Start-Sleep -Seconds $Delay
        }
    }
    
    return @{ Success = $false; Error = "经过$RetryCount次尝试后仍无法访问服务" }
}

# 安装模型函数
function Install-LLMModel {
    param(
        [string]$ModelName = $Config.ModelName
    )
    
    try {
        Write-Host "&#129504; 正在下载模型: $ModelName..." -ForegroundColor Yellow
        
        # 检查模型是否已存在
        $models = & $Config.OllamaExe list
        if ($models -match $ModelName) {
            Write-Host "&#9989; 模型已存在: $ModelName" -ForegroundColor Green
            return @{ Success = $true; Message = "模型已存在" }
        }
        
        # 下载新模型
        $pullProcess = Start-Process -FilePath $Config.OllamaExe -ArgumentList "pull $ModelName" -NoNewWindow -PassThru
        $pullProcess.WaitForExit()
        
        if ($pullProcess.ExitCode -eq 0) {
            Write-Host "&#9989; 模型下载完成: $ModelName" -ForegroundColor Green
            return @{ Success = $true; Message = "模型下载完成" }
        }
        else {
            throw "模型下载失败，退出码: $($pullProcess.ExitCode)"
        }
    }
    catch {
        Write-Error "&#10060; 模型安装失败: $($_.Exception.Message)"
        return @{ Success = $false; Error = $_.Exception.Message }
    }
}

# 主执行函数
function Start-Deployment {
    try {
        Initialize-Logger
        Write-Host "&#127942; 开始部署本地AI助手..." -ForegroundColor Cyan
        
        # 检查依赖
        Write-Host "&#128269; 检查系统依赖..."
        if (!(Test-OllamaAvailable)) {
            throw "Ollama不可用，请先安装并配置环境变量"
        }
        
        # 启动服务
        $startResult = Start-OllamaService
        if (!$startResult.Success) {
            throw "服务启动失败: $($startResult.Error)"
        }
        
        # 改进的健康检查（增加更多端点验证）
        Write-Host "&#128260; 进行多阶段健康检查..."
        
        # 第一阶段：基本连接检查
        $healthCheck = Test-OllamaHealth -RetryCount $Config.MaxRetries -Delay $Config.RetryDelay
        if (!$healthCheck.Success) {
            throw "基础健康检查失败: $($healthCheck.Error)"
        }
        
        # 第二阶段：API功能检查
        Write-Host "&#127760; 检查API功能..."
        $apiCheck = Test-OllamaHealth -Endpoint "api/version" -RetryCount 3 -Delay 1
        if (!$apiCheck.Success) {
            throw "API功能检查失败"
        }
        
        Write-Host "&#9989; 所有健康检查通过!" -ForegroundColor Green
        
        # 安装模型
        Write-Host "&#129513; 准备安装LLM模型..."
        $installResult = Install-LLMModel
        if (!$installResult.Success) {
            throw "LLM模型安装失败: $($installResult.Error)"
        }
        
        Write-Host "&#127881; 部署完成! 服务运行在 PID: $($startResult.ProcessId), 端口: $($Config.ServerPort)" -ForegroundColor Green
        Write-Host "&#128214; 查看日志: $($Config.LogDirectory)\transcript_*.log"
        Write-Host "&#128172; 测试命令: ollama run $($Config.ModelName)"
        
        if (!$PassThru) {
            Read-Host "按Enter键继续启动Gradio界面..."
        }
        
        return @{ Success = $true; ProcessId = $startResult.ProcessId }
    }
    catch {
        Write-Error "&#128161; 部署失败: $($_.Exception.Message)"
        if ($PassThru) {
            throw $_
        }
        exit 1
    }
}

# 清理函数
function Cleanup-Service {
    param(
        [int]$ProcessId = $script:OllamaServiceInfo.ProcessId
    )
    
    if ($ProcessId -and (Get-Process -Id $ProcessId -ErrorAction SilentlyContinue)) {
        Stop-Process -Id $ProcessId -Force -ErrorAction SilentlyContinue
        Write-Host "&#128721; 已停止Ollama服务 (PID: $ProcessId)" -ForegroundColor Red
        $script:OllamaServiceInfo.IsRunning = $false
    }
}

# 异常处理
trap {
    Write-Error "&#128165; 发生未处理的异常: $($_.Exception.Message)"
    Cleanup-Service
    exit 1
}

# 执行部署
if ($PassThru) {
    $deployResult = Start-Deployment
    if ($deployResult.Success) {
        Cleanup-Service
    }
}
else {
    try {
        $deployResult = Start-Deployment
        
        # 启动Python Gradio应用
        $pythonScript = Join-Path $Config.WorkDir "chat_interface.py"
        if (Test-Path $pythonScript) {
            Write-Host "&#128640; 启动Gradio界面..."
            Start-Process python "$pythonScript" -NoNewWindow
        }
        else {
            Write-Error "&#10060; Gradio应用脚本不存在: $pythonScript"
            exit 1
        }
        
        # 等待用户决定何时关闭服务
        Write-Host "&#128221; 按Ctrl+C终止Gradio应用并停止Ollama服务..."
        [void][System.Console]::ReadKey($true)
        Cleanup-Service
    }
    catch {
        Cleanup-Service
        throw $_
    }
}
