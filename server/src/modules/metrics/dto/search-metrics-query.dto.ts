import { Type } from 'class-transformer';
import { ApiPropertyOptional } from '@nestjs/swagger';
import { IsInt, IsOptional, IsString, Max, MaxLength, Min } from 'class-validator';

export class SearchMetricsQueryDto {
  @ApiPropertyOptional({
    example: '血糖',
    description: '搜索关键词（匹配编码 / 名称 / 别名，不区分大小写）',
  })
  @IsOptional()
  @IsString()
  @MaxLength(64)
  q?: string;

  @ApiPropertyOptional({
    example: 20,
    description: '返回条数上限（1~50，默认 20）',
  })
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(50)
  limit?: number;
}
