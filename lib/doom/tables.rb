# DOOM generic portado do python_doom para Ruby.
#
# Por Wagner Nunes da Silva
#
# vagucs@bol.com.br
# vagucs@vagucs.com.br
# vagucs@gmail.com
#
# www.vagucs.com.br
#
# finesine, finetangent e tantoangle, geradas na largada.

module Doom
  module Tables
    module_function

    def finesine
      @finesine
    end

    def finetangent
      @finetangent
    end

    def tantoangle
      @tantoangle
    end

    def init_tables
      return if @finesine && !@finesine.empty?

      # ≡ tables.py:37-39: as tres tabelas sao as vanilla exatas (tables_data.rb).
      @finesine = TablesData::FINESINE
      # ≡ tables.py:40-41: finetangent/tantoangle sao as tabelas vanilla exatas
      # (tables_data.py), nao valores recalculados com Math.tan/Math.atan.
      @finetangent = TablesData::FINETANGENT
      @tantoangle = TablesData::TANTOANGLE
    end

    def finesine_at(index)
      @finesine[index]
    end

    def fine_sin(angle)
      @finesine[(Compat.as_u32(angle) >> Defs::ANGLETOFINESHIFT) & Defs::FINEMASK]
    end

    def fine_cos(angle)
      # ≡ tables.py:48-51: índice sem FINEMASK sobre a tabela estendida.
      @finesine[((Compat.as_u32(angle) >> Defs::ANGLETOFINESHIFT) & Defs::FINEMASK) + Defs::FINEANGLES / 4]
    end

    def slope_div(num, den)
      return Defs::SLOPERANGE if den < 512

      ans = (num << 3) / (den >> 8)
      ans > Defs::SLOPERANGE ? Defs::SLOPERANGE : ans
    end
  end
end
