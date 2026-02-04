#!/usr/bin/env python3
"""
&#128640; 安全AI助手 v8.0 | 完美兼容版
特性: 正确上下文管理 + 稳定运行 + 优雅界面
最后更新: 2026-02-05
"""

import gradio as gr
import ollama
from typing import List, Tuple
import logging

# 配置设置
CONFIG = {
    "APP_TITLE": "&#129302; 智能安全助手",
    "SERVER_PORT": 7860,
    "DEFAULT_MODEL": "deepseek-r1:7b"
}

class PerfectApp:
    """完美应用类 - 确保所有操作都在Blocks上下文中"""
    
    def __init__(self):
        self.demo = None
        self.setup_logging()
    
    def setup_logging(self):
        """配置日志系统"""
        logging.basicConfig(level=logging.INFO)
        self.logger = logging.getLogger(__name__)
    
    def create_interface(self):
        """创建界面并在同一上下文中绑定事件"""
        try:
            # 创建主Blocks
            self.demo = gr.Blocks(title=CONFIG["APP_TITLE"])
            
            # 在Blocks上下文中创建组件和绑定事件
            with self.demo:
                self.create_components()
                self.bind_events()  # 在同一个with块中绑定事件
            
            return True
        except Exception as e:
            self.logger.error(f"界面创建失败: {e}")
            return False
    
    def create_components(self):
        """创建UI组件"""
        # 标题
        gr.Markdown(f"# &#128640; {CONFIG['APP_TITLE']}")
        
        # 输入区域
        with gr.Column():
            self.user_input = gr.Textbox(
                label="请输入您的问题",
                placeholder="在这里输入您的疑问...",
                interactive=True
            )
            
            with gr.Row():
                self.submit_btn = gr.Button("发送消息", variant="primary")
                self.clear_btn = gr.Button("清空对话", variant="secondary")
        
        # 聊天显示
        self.chatbot = gr.Chatbot(label="对话历史", height=300)
        
        # 示例数据
        gr.Examples(
            examples=[
                ["你好！介绍一下你自己"],
                ["帮我写Python代码实现冒泡排序"]
            ],
            inputs=self.user_input,
            label="试试这些问题"
        )
    
    def bind_events(self):
        """在正确的上下文中绑定事件"""
        try:
            # 发送消息事件（在Blocks上下文中）
            self.submit_btn.click(
                fn=self.handle_message,
                inputs=self.user_input,
                outputs=self.chatbot
            )
            
            # 回车键提交
            self.user_input.submit(
                fn=self.handle_message,
                inputs=self.user_input,
                outputs=self.chatbot
            )
            
            # 清空对话
            self.clear_btn.click(
                fn=lambda: [],
                outputs=self.chatbot
            )
            
        except Exception as e:
            self.logger.critical(f"事件绑定失败: {e}")
            raise
    
    def handle_message(self, message: str) -> List[Tuple[str, str]]:
        """处理用户消息"""
        if not message or not message.strip():
            return []
        
        try:
            client = ollama.Client()
            response = client.chat(
                model=CONFIG["DEFAULT_MODEL"],
                messages=[{"role": "user", "content": message.strip()}]
            )
            return [(message.strip(), response['message']['content'])]
        except Exception as e:
            return [(message.strip(), f"错误: {str(e)}")]
    
    def launch(self):
        """启动应用程序"""
        try:
            if not self.create_interface():
                raise RuntimeError("界面初始化失败")
            
            # 使用基础启动参数
            self.demo.launch(
                server_port=CONFIG["SERVER_PORT"],
                show_api=False
            )
            
        except Exception as e:
            self.logger.critical(f"启动失败: {e}")
            raise

def main():
    """主函数入口"""
    try:
        app = PerfectApp()
        app.launch()
    except KeyboardInterrupt:
        print("\n&#128640; 应用程序已正常关闭")
    except Exception as e:
        print(f"&#10060; 严重错误: {e}")
        input("按Enter键退出...")

if __name__ == "__main__":
    main()
