import { PartialType } from '@nestjs/swagger';
import { CreateHealthItemDto } from './create-health-item.dto.js';

export class UpdateHealthItemDto extends PartialType(CreateHealthItemDto) {}
