import { Module } from '@nestjs/common';
import { ChatService } from './chat.service.js';
import { ContextBuilder } from './context-builder.js';
import { PromptTemplates } from './prompt-templates.js';
import { OpenAICompatibleProvider } from './provider/openai-compatible.provider.js';
import { LLM_PROVIDER } from './provider/llm-provider.interface.js';
import { IntentClassifier } from './safety/intent-classifier.js';
import { OutputGuard } from './safety/output-guard.js';
import { PiiRedactor } from './safety/pii-redactor.js';
import { RedFlagDetector } from './safety/red-flag.detector.js';
import { TopicGuard } from './safety/topic-guard.js';

@Module({
  providers: [
    { provide: LLM_PROVIDER, useClass: OpenAICompatibleProvider },
    ContextBuilder,
    PromptTemplates,
    PiiRedactor,
    IntentClassifier,
    TopicGuard,
    RedFlagDetector,
    OutputGuard,
    ChatService,
  ],
  exports: [
    LLM_PROVIDER,
    ContextBuilder,
    PromptTemplates,
    PiiRedactor,
    IntentClassifier,
    TopicGuard,
    RedFlagDetector,
    OutputGuard,
    ChatService,
  ],
})
export class AiModule {}
